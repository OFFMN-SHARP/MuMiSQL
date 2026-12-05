unit Platform;
{ 跨平台最小运行库：DOS(实模式/无扩展) / Windows(NT) / Linux / Darwin / *BSD }

{$IFDEF FPC}
  {$MODE OBJFPC}
  {$H-}        { 默认 ShortString，与 string[n] 语义一致，DOS 上更省内存 }
{$ENDIF}

interface

type
  ConsoleHandle = record
    Title:   string[255];
    SizeX:   LongInt;
    SizeY:   LongInt;
    WorkDir: string[255];
  end;

  FileStreamStruct = record
    Handle:   LongInt;
    Name:     string[12];    { 8.3 文件名 }
    Path:     string[255];   { 完整路径 }
    Mode:     Byte;          { fmRead / fmWrite }
    Size:     LongInt;
    Position: LongInt;
  end;

const
  fmRead  = 0;
  fmWrite = 1;

{$IFDEF MSDOS}
  TargetOS = 'DOS';
{$ENDIF}
{$IFDEF LINUX}
  TargetOS = 'Linux';
{$ENDIF}
{$IFDEF DARWIN}
  TargetOS = 'Darwin';
{$ENDIF}
{$IFDEF BSD}
  TargetOS = 'BSD';
{$ENDIF}
{$IFDEF MSWINDOWS}
  TargetOS = 'NT';
{$ENDIF}

{$IFDEF UNIX}
  PathSep = '/';
{$ELSE}
  PathSep = '\';
{$ENDIF}

var
  FileStream: FileStreamStruct;
  Console:    ConsoleHandle;
  FileBuffer: string[255];       { ReadFile 读出的内容（扩展） }

{ ---------------- 控制台 ---------------- }
procedure OpenConsole(Title: string[255]);
procedure CloseConsole;
function  ReadConsoleInput: string[255];
procedure WriteConsole(Text: string[255]);

{ ---------------- 时间 ------------------ }
{ 返回“当日 0 点起的秒数”(0..86399)，各平台一致 }
function  GetTime: LongInt;

{ ---------------- 文件 ------------------ }
function  CreateFile(Name: string[12]): Boolean;      { 新建/清空，成功后为读写模式 }
function  ReadFile(StartSub, EndSub: LongInt): Boolean; { 0 基偏移，闭区间；结果在 FileBuffer }
function  WriteFile(StartSub: LongInt; Text: string[255]): Boolean;
function  ChangeFileName(Text: string[12]): Boolean;
function  GetFileName: string[12];
procedure ChangeFileMode;                              { fmRead <-> fmWrite 翻转 }
procedure CloseFile;
procedure SelectFile(var FS: FileStreamStruct);

{ ---------------- 扩展 ------------------ }
function  GetFileBuffer: string[255];
function  FileOpened: Boolean;

implementation

uses
{$IFDEF MSDOS}
  Dos;
{$ELSE}
  {$IFDEF MSWINDOWS}Windows, {$ENDIF}
  {$IFDEF UNIX}BaseUnix, {$ENDIF}
  SysUtils;
{$ENDIF}

var
  DiskFile: File;              { 底层 RTL 文件变量 }
  DiskOpen: Boolean;

{$IFDEF UNIX}
type
  TWinSize = record
    ws_row, ws_col, ws_xpixel, ws_ypixel: Word;
  end;
const
{$IFDEF LINUX}
  TIOCGWINSZ_REQ = $5413;
{$ELSE}
  TIOCGWINSZ_REQ = $40087468;  { Darwin / FreeBSD / NetBSD / OpenBSD }
{$ENDIF}
{$ENDIF}

{$IFDEF MSWINDOWS}
var
  PCharBuf: array[0..256] of Char;

function ToPChar(const S: ShortString): PChar;
var
  I: Integer;
begin
  for I := 1 to Length(S) do
    PCharBuf[I - 1] := S[I];
  PCharBuf[Length(S)] := #0;
  Result := @PCharBuf[0];
end;
{$ENDIF}

{ ===================================================================== }
{                      平台相关：控制台底层                              }
{ ===================================================================== }

{$IFDEF MSDOS}
{ 只用 int 10h / int 21h，无 ANSI、无扩展内存、无行缓冲指针，DPMI 也安全 }

procedure OSWriteChar(C: Char);
var
  R: Registers;
begin
  R.AH := $02;                 { DOS: 输出字符到标准输出 }
  R.DL := Byte(Ord(C));
  Intr($21, R);
end;

procedure OSWrite(const S: ShortString);
var
  I: Integer;
begin
  for I := 1 to Length(S) do
    OSWriteChar(S[I]);
end;

procedure OSWriteCrLf;
begin
  OSWriteChar(#13);
  OSWriteChar(#10);
end;

procedure OSClear;
var
  R: Registers;
  Mode: Byte;
begin
  R.AH := $0F;                 { int 10h AH=0Fh: 取当前显示模式 }
  Intr($10, R);
  Mode := R.AL and $7F;
  if Mode > 7 then Mode := 3;  { 图形模式不切回，退到 80x25 文本 }
  R.AH := $00;                 { 重设文本模式 = 清屏 + 光标归位 }
  R.AL := Mode;
  R.BH := 0;
  Intr($10, R);
end;

procedure OSSetTitle(const T: ShortString);
begin
  { 纯 DOS 文本模式没有窗口标题，空实现 }
end;

procedure OSGetScreenSize(var X, Y: LongInt);
var
  R: Registers;
  Mode: Byte;
begin
  R.AH := $0F;
  Intr($10, R);
  Mode := R.AL and $7F;
  case Mode of
    0, 1: begin X := 40; Y := 25; end;
  else
    X := 80; Y := 25;          { 模式 2/3/7 等 }
  end;
end;

function OSReadLine: ShortString;
var
  R: Registers;
  C: Char;
  S: ShortString;
begin
  S := '';
  repeat
    R.AH := $08;               { DOS: 读字符不回显，回显自己做，完全可控 }
    Intr($21, R);
    C := Chr(R.AL);
    if C = #0 then
    begin
      R.AH := $08; Intr($21, R);   { 扩展键，吃掉扫描码后忽略 }
      Continue;
    end
    else if C = #13 then
    begin
      OSWriteCrLf;
      Break;
    end
    else if C = #8 then
    begin
      if Ord(S[0]) > 0 then
      begin
        S[0] := Chr(Ord(S[0]) - 1);
        OSWriteChar(#8); OSWriteChar(' '); OSWriteChar(#8);
      end;
    end
    else if Ord(C) >= 32 then
    begin
      if Ord(S[0]) < 255 then
      begin
        S[0] := Chr(Ord(S[0]) + 1);
        S[Ord(S[0])] := C;
        OSWriteChar(C);
      end;
    end;
  until False;
  Result := S;
end;
{$ENDIF}

{$IFDEF UNIX}
procedure OSWrite(const S: ShortString);
begin
  Write(S);
end;

procedure OSWriteCrLf;
begin
  WriteLn;
end;

procedure OSClear;
begin
  Write(#27'[2J', #27'[H');
end;

procedure OSSetTitle(const T: ShortString);
begin
  Write(#27']0;', T, #7);
end;

procedure OSGetScreenSize(var X, Y: LongInt);
var
  WS: TWinSize;
  V: ShortString;
begin
  X := 0; Y := 0;
  FillChar(WS, SizeOf(WS), 0);
  if fpIOCtl(1, TIOCGWINSZ_REQ, @WS) = 0 then   { 1 = stdout }
  begin
    if WS.ws_col > 0 then X := WS.ws_col;
    if WS.ws_row > 0 then Y := WS.ws_row;
  end;
  if (X = 0) or (Y = 0) then
  begin
    V := GetEnvironmentVariable('COLUMNS');
    if V <> '' then X := StrToIntDef(V, 0);
    V := GetEnvironmentVariable('LINES');
    if V <> '' then Y := StrToIntDef(V, 0);
  end;
  if X <= 0 then X := 80;
  if Y <= 0 then Y := 25;
end;

function OSReadLine: ShortString;
var
  S: AnsiString;
begin
  S := '';
  ReadLn(S);
  Result := S;                 { 超长自动截断为 255 }
end;
{$ENDIF}

{$IFDEF MSWINDOWS}
procedure OSWrite(const S: ShortString);
begin
  Write(S);
end;

procedure OSWriteCrLf;
begin
  WriteLn;
end;

procedure OSClear;
var
  H: THandle;
  Info: TConsoleScreenBufferInfo;
  C: TCoord;
  Written: DWORD;
  Cells: DWORD;
begin
  H := GetStdHandle(STD_OUTPUT_HANDLE);
  if (H = INVALID_HANDLE_VALUE) or (H = 0) then Exit;
  if not GetConsoleScreenBufferInfo(H, Info) then Exit;
  Cells := DWORD(Info.dwSize.X) * DWORD(Info.dwSize.Y);
  C.X := 0; C.Y := 0;
  FillConsoleOutputCharacterA(H, ' ', Cells, C, Written);
  FillConsoleOutputAttribute(H, Info.wAttributes, Cells, C, Written);
  SetConsoleCursorPosition(H, C);
end;

procedure OSSetTitle(const T: ShortString);
begin
  SetConsoleTitleA(ToPChar(T));
end;

procedure OSGetScreenSize(var X, Y: LongInt);
var
  H: THandle;
  Info: TConsoleScreenBufferInfo;
begin
  X := 80; Y := 25;
  H := GetStdHandle(STD_OUTPUT_HANDLE);
  if (H = INVALID_HANDLE_VALUE) or (H = 0) then Exit;
  if GetConsoleScreenBufferInfo(H, Info) then
  begin
    X := Info.srWindow.Right  - Info.srWindow.Left + 1;
    Y := Info.srWindow.Bottom - Info.srWindow.Top  + 1;
  end;
end;

function OSReadLine: ShortString;
var
  S: AnsiString;
begin
  S := '';
  ReadLn(S);
  Result := S;
end;
{$ENDIF}

{ ===================================================================== }
{                          内部控制台封装                                }
{ ===================================================================== }

procedure OpenConsole(Title: string[255]);
begin
  Console.Title := Title;
  OSSetTitle(Title);
  OSGetScreenSize(Console.SizeX, Console.SizeY);
  OSClear;
end;

procedure CloseConsole;
begin
  OSClear;
  OSSetTitle('');
end;

function ReadConsoleInput: string[255];
begin
  Result := OSReadLine;
end;

procedure WriteConsole(Text: string[255]);
begin
  OSWrite(Text);
  OSWriteCrLf;
end;

{ ===================================================================== }
{                            时间                                       }
{ ===================================================================== }

function GetTime: LongInt;
{$IFDEF MSDOS}
var
  R: Registers;
{$ELSE}
var
  H, M, S, MS: Word;
{$ENDIF}
begin
{$IFDEF MSDOS}
  R.AH := $2C;                         { int 21h AH=2Ch: 取系统时间 }
  Intr($21, R);
  Result := LongInt(R.CH) * 3600 + LongInt(R.CL) * 60 + LongInt(R.DH);
{$ELSE}
  DecodeTime(Now, H, M, S, MS);
  Result := LongInt(H) * 3600 + LongInt(M) * 60 + LongInt(S);
{$ENDIF}
end;

{ ===================================================================== }
{                            文件                                       }
{ ===================================================================== }

{ --- 工具 --- }

function MakePath(const N: string[12]): string[255];
var
  D: string[255];
  L: Integer;
begin
  D := Console.WorkDir;
  L := Length(D);
  if L = 0 then
    Result := N                             { 空 WorkDir = 当前目录 }
  else
  begin
    if D[L] <> PathSep then
      D := D + PathSep;
    Result := D + N;
  end;
end;

function Valid83(const N: string[12]): Boolean;
var
  I, DotPos, L: Integer;
  C: Char;
begin
  Result := False;
  L := Length(N);
  if L = 0 then Exit;
  DotPos := 0;
  for I := 1 to L do
  begin
    C := N[I];
    if Ord(C) < 32 then Exit;
    if C = '.' then
    begin
      if DotPos <> 0 then Exit;             { 多个点 }
      DotPos := I;
    end
    else if C in ['\', '/', ':', '*', '?', '"', '<', '>', '|'] then
      Exit;
  end;
  if DotPos = 0 then
    Result := L <= 8
  else
    Result := (DotPos > 1) and (DotPos - 1 <= 8) and (L - DotPos <= 3);
end;

function SeekTo(const Pos: LongInt): Boolean;
begin
  {$I-}
  Seek(DiskFile, Pos);                      { 记录长度已设为 1，等价字节偏移 }
  Result := IOResult = 0;
  {$I+}
end;

{ --- 打开已存在的文件 --- }

function OpenExisting(const FileName: string[255];
                      const ShortName: string[12];
                      const AMode: Byte): Boolean;
var
  Res: Integer;
begin
  Result := False;
  if DiskOpen then CloseFile;

  AssignFile(DiskFile, FileName);
  if AMode = fmRead then FileMode := 0 else FileMode := 2;

  {$I-}
  Reset(DiskFile, 1);                       { 0 = 只读, 2 = 读写 }
  Res := IOResult;
  {$I+}

  if Res <> 0 then
  begin
    FileStream.Handle := -1;
    Exit;
  end;

  DiskOpen := True;
  FileStream.Handle   := LongInt(FileRec(DiskFile).Handle);
  FileStream.Name     := ShortName;
  FileStream.Path     := FileName;
  FileStream.Mode     := AMode;
  FileStream.Position := 0;
  {$I-}
  FileStream.Size     := LongInt(FileSize(DiskFile));
  if IOResult <> 0 then FileStream.Size := 0;
  {$I+}
  Result := True;
end;

{ --- 对外接口 --- }

function CreateFile(Name: string[12]): Boolean;
var
  P: string[255];
  Res: Integer;
begin
  Result := False;
  if not Valid83(Name) then Exit;
  P := MakePath(Name);
  CloseFile;

  AssignFile(DiskFile, P);
  FileMode := 2;                            { 建出来就是可读可写 }
  {$I-}
  Rewrite(DiskFile, 1);
  Res := IOResult;
  {$I+}
  if Res <> 0 then
  begin
    FileStream.Handle := -1;
    Exit;
  end;

  DiskOpen := True;
  FileStream.Handle   := LongInt(FileRec(DiskFile).Handle);
  FileStream.Name     := Name;
  FileStream.Path     := P;
  FileStream.Mode     := fmWrite;
  FileStream.Size     := 0;
  FileStream.Position := 0;
  Result := True;
end;

function ReadFile(StartSub, EndSub: LongInt): Boolean;
var
  Count, Got, I: LongInt;
  Buf: array[0..255] of Byte;
begin
  Result := False;
  FileBuffer := '';
  if not DiskOpen then Exit;
  if StartSub < 0 then StartSub := 0;
  if EndSub < StartSub then Exit;
  if StartSub >= FileStream.Size then Exit;      { 超出文件尾 }

  Count := EndSub - StartSub + 1;
  if Count > 255 then Count := 255;              { string[255] 容量 }

  if not SeekTo(StartSub) then Exit;

  Got := 0;
  {$I-}
  BlockRead(DiskFile, Buf, Count, Got);
  {$I+}
  if IOResult <> 0 then Exit;

  FileBuffer[0] := Chr(Got);
  for I := 1 to Got do
    FileBuffer[I] := Chr(Buf[I - 1]);
  FileStream.Position := StartSub + Got;
  Result := True;
end;

function WriteFile(StartSub: LongInt; Text: string[255]): Boolean;
var
  Count, Written: LongInt;
begin
  Result := False;
  if not DiskOpen then Exit;
  if FileStream.Mode <> fmWrite then Exit;       { 只读模式下拒绝写 }
  if StartSub < 0 then StartSub := 0;

  Count := Length(Text);
  if Count = 0 then
  begin
    Result := True;
    Exit;
  end;

  if not SeekTo(StartSub) then Exit;

  Written := 0;
  {$I-}
  BlockWrite(DiskFile, Text[1], Count, Written);
  {$I+}
  if IOResult <> 0 then Exit;

  FileStream.Position := StartSub + Written;
  if FileStream.Position > FileStream.Size then
    FileStream.Size := FileStream.Position;
  Result := Written = Count;
end;

function ChangeFileName(Text: string[12]): Boolean;
var
  OldPath, NewPath: string[255];
  OldName: string[12];
  OldMode: Byte;
  OldPos: LongInt;
begin
  Result := False;
  if not DiskOpen then Exit;
  if not Valid83(Text) then Exit;

  OldPath := FileStream.Path;
  OldName := FileStream.Name;
  OldMode := FileStream.Mode;
  OldPos  := FileStream.Position;
  NewPath := MakePath(Text);

  { 先关再改名：Windows 上对已打开文件改名会失败 }
  {$I-}
  System.CloseFile(DiskFile);
  IOResult;
  {$I+}
  DiskOpen := False;

  {$I-}
  System.Rename(DiskFile, NewPath);
  {$I+}
  if IOResult <> 0 then
  begin
    { 改名失败，恢复原文件，尽量保持现场 }
    if OpenExisting(OldPath, OldName, OldMode) then
      if SeekTo(OldPos) then FileStream.Position := OldPos;
    Exit;
  end;

  Result := OpenExisting(NewPath, Text, OldMode);
  if Result then
    if SeekTo(OldPos) then FileStream.Position := OldPos;
end;

function GetFileName: string[12];
begin
  Result := FileStream.Name;
end;

procedure ChangeFileMode;
var
  P: string[255];
  N: string[12];
  OldMode, NewMode: Byte;
  Posn: LongInt;
begin
  if not DiskOpen then Exit;
  P := FileStream.Path;
  N := FileStream.Name;
  OldMode := FileStream.Mode;
  Posn := FileStream.Position;

  if OldMode = fmRead then NewMode := fmWrite else NewMode := fmRead;

  if OpenExisting(P, N, NewMode) then
  begin
    if SeekTo(Posn) then FileStream.Position := Posn;
  end
  else
  begin
    { 例如只读文件要求改可写失败：退回原模式 }
    if OpenExisting(P, N, OldMode) then
      if SeekTo(Posn) then FileStream.Position := Posn;
  end;
end;

procedure CloseFile;
begin
  if DiskOpen then
  begin
    {$I-}
    System.CloseFile(DiskFile);
    IOResult;
    {$I+}
    DiskOpen := False;
  end;
  FileStream.Handle := -1;
end;

procedure SelectFile(var FS: FileStreamStruct);
var
  P: string[255];
  N: string[12];
  M: Byte;
begin
  P := FS.Path;
  N := FS.Name;
  M := FS.Mode;
  if M <> fmWrite then M := fmRead;
  if (P = '') and (N = '') then Exit;

  if P = '' then
    P := MakePath(N)
  else if (Pos(PathSep, P) = 0) and (Pos(':', P) = 0) then
    P := MakePath(P);                        { 只给了裸文件名，补 WorkDir }

  if not OpenExisting(P, N, M) then
  begin
    FS.Handle := -1;
    Exit;
  end;

  if FS.Position > 0 then
    if SeekTo(FS.Position) then FileStream.Position := FS.Position;

  FS := FileStream;                          { 回写规范化后的结果 }
end;

function GetFileBuffer: string[255];
begin
  Result := FileBuffer;
end;

function FileOpened: Boolean;
begin
  Result := DiskOpen;
end;

initialization
  DiskOpen := False;
  FillChar(FileStream, SizeOf(FileStream), 0);
  FileStream.Handle := -1;
  FileStream.Mode   := fmRead;
  FileBuffer := '';
  FillChar(Console, SizeOf(Console), 0);
  Console.SizeX := 80;
  Console.SizeY := 25;

finalization
  CloseFile;
end.

