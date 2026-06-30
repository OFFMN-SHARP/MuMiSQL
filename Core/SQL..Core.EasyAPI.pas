unit SQL.Core.EasyAPI;

{$mode ObjFPC}{$H+}

interface

uses
SysUtils,Classes;

type
  TSQLConfigure = class
  public
    User:String;
    Password:String;
    SQLFilePath:String;
    TimeOut:Integer;
    constructor NewConfigure;
  end;

function InitializeSQL():String;
function NewSQL(var SQLConfig:TSQLConfigure):String;
function LoadSQL(var SQLConfig:TSQLConfigure):String;
function ConfigureSQL(var User:String;var Password:String;var SQLFilePath:String;var TimeOut:Integer):TSQLConfigure;
function QuickServer(var ServerIP:String;var ServerPort:Integer):String;
function DestorySQLJobs:String;
function GetLogs:TStringList;
procedure GetAbout;

implementation
constructor TSQLConfigure.NewConfigure;
begin
  User:='root';
  Password:='root';
  TimeOut:=30;
  SQLFilePath:='./mumi_default_sql';
end;

end;

