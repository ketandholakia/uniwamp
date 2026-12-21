unit Core.UniWamp.ServiceSupervisor;

interface

uses
  System.SysUtils,
  Core.UniWamp.ServiceLifecycle;

type
  TServiceProcessState = record
    Running: Boolean;
    ProcessId: Cardinal;
    Source: string;
    Identity: TProcessIdentity;
  end;

  TServiceProcessSupervisor = class
  public
    class function ResolveOwnedProcess(const StoredProcessId: Cardinal; const ExpectedExePath,
      PidFileName: string): TServiceProcessState; static;
    class function StopOwnedProcess(const State: TServiceProcessState;
      const ForceAfterMs: Cardinal = 4000): Boolean; static;
  end;

implementation

uses
  System.Classes,
  System.IOUtils;

class function TServiceProcessSupervisor.ResolveOwnedProcess(
  const StoredProcessId: Cardinal; const ExpectedExePath, PidFileName: string): TServiceProcessState;
var
  PidText: string;
  ParsedPid: UInt64;
  FilePid: Cardinal;
  ErrorMessage: string;
  Backend: IProcessBackend;
  Found: TServiceProcessState;

  function TryResolve(const Candidate: Cardinal; const Source: string): Boolean;
  var
    Identity: TProcessIdentity;
  begin
    Result := False;
    if Candidate = 0 then
      Exit;
    Identity := Default(TProcessIdentity);
    if not Backend.GetProcessIdentity(Candidate, Identity, ErrorMessage) then
      Exit;
    if not SameText(NormalizeIdentityPath(Identity.ImagePath), NormalizeIdentityPath(ExpectedExePath)) then
      Exit;
    Found.Running := True;
    Found.ProcessId := Candidate;
    Found.Source := Source;
    Found.Identity := Identity;
    Result := True;
  end;

begin
  Result.Running := False;
  Result.ProcessId := 0;
  Result.Source := '';
  Result.Identity := Default(TProcessIdentity);
  Found := Result;
  Backend := CreateDefaultProcessBackend;

  if (StoredProcessId <> 0) and TryResolve(StoredProcessId, 'stored') then
  begin
    Result := Found;
    Exit;
  end;

  if (PidFileName = '') or not FileExists(PidFileName) then
    Exit;

  try
    PidText := Trim(TFile.ReadAllText(PidFileName, TEncoding.UTF8));
  except
    Exit;
  end;

  if not TryStrToUInt64(PidText, ParsedPid) then
    Exit;
  if ParsedPid > High(Cardinal) then
    Exit;

  FilePid := Cardinal(ParsedPid);
  if TryResolve(FilePid, 'pid-file') then
    Result := Found;
end;

class function TServiceProcessSupervisor.StopOwnedProcess(
  const State: TServiceProcessState; const ForceAfterMs: Cardinal): Boolean;
var
  Backend: IProcessBackend;
  Status: TIdentityStatus;
  ErrorMessage: string;
begin
  if not State.Running or (State.ProcessId = 0) then
    Exit(True);
  if (State.Identity.ProcessId = 0) or (State.Identity.ImagePath = '') or
     (State.Identity.CreationTime = 0) then
    Exit(False);
  Backend := CreateDefaultProcessBackend;
  Status := VerifyProcessIdentity(State.Identity, Backend);
  if Status <> idVerified then
    Exit(False);
  Result := Backend.TerminateVerifiedProcess(State.Identity, ErrorMessage);
end;

end.
