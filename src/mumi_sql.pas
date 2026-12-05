{$IFDEF MSDOS}
program MuMiSQL;
{$ELSE}
library MuMiSQL;
{$ENDIF}
uses
  Platform;
{$IFNDEF MSDOS}
exports

{$ENDIF}
begin
  {$IFDEF MSDOS}
  ReadConsoleInput();
  {$ELSE}
  {$ENDIF}
end;
