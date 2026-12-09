' run-hidden.vbs - silent, cheap launcher for patch-cua.ps1.
'
' Two jobs:
'   1. No console window. pwsh.exe / powershell.exe are console-subsystem
'      binaries: Task Scheduler creates the window before the shell can apply
'      -WindowStyle Hidden, so every run flashes a black rectangle. wscript.exe
'      is GUI-subsystem, so no console is ever allocated.
'   2. No pwsh spawn unless something actually changed. The signature below is
'      built from the plugin version directories plus the materialization key.
'      If it matches guard.state, we quit in ~15 ms having started nothing.
'      Only a real change (usually: the app updated) pays for a full run.
'
' Safe to run by hand.

Option Explicit

Dim fso, sh, root, codexHome, statePath, sig, prev, shellExe, cmd

Set fso = CreateObject("Scripting.FileSystemObject")
Set sh  = CreateObject("WScript.Shell")

root = fso.GetParentFolderName(WScript.ScriptFullName)

codexHome = sh.ExpandEnvironmentStrings("%CODEX_HOME%")
If InStr(codexHome, "%") > 0 Then
    codexHome = sh.ExpandEnvironmentStrings("%USERPROFILE%") & "\.codex"
End If

If Not fso.FolderExists(codexHome) Then WScript.Quit 0

sig = Signature(fso, codexHome)
If sig = "" Then WScript.Quit 0

statePath = root & "\guard.state"
prev = ""
If fso.FileExists(statePath) Then
    Dim sf
    Set sf = fso.OpenTextFile(statePath, 1)
    If Not sf.AtEndOfStream Then prev = Trim(sf.ReadAll)
    sf.Close
End If

If sig = prev Then WScript.Quit 0

shellExe = "powershell.exe"
If fso.FileExists("C:\Program Files\PowerShell\7\pwsh.exe") Then
    shellExe = "C:\Program Files\PowerShell\7\pwsh.exe"
End If

cmd = """" & shellExe & """" _
    & " -NoProfile -NonInteractive -ExecutionPolicy Bypass" _
    & " -File """ & root & "\patch-cua.ps1"" -Quiet"

' 0 = hidden window, True = wait, so we only record the signature after success
sh.Run cmd, 0, True

Dim of
Set of = fso.OpenTextFile(statePath, 2, True)
of.Write sig
of.Close

' ---------------------------------------------------------------- helpers

Function Signature(fso, home)
    Dim bases, plugins, s, i, j, p, d

    bases = Array( _
        home & "\plugins\cache\openai-bundled", _
        home & "\.tmp\bundled-marketplaces\openai-bundled\plugins" _
    )
    plugins = Array("computer-use", "browser", "chrome", "unified-computer-use")

    s = ""
    For i = 0 To UBound(bases)
        For j = 0 To UBound(plugins)
            p = bases(i) & "\" & plugins(j)
            If fso.FolderExists(p) Then
                s = s & plugins(j) & ":"
                For Each d In fso.GetFolder(p).SubFolders
                    s = s & d.Name & ","
                Next
                s = s & ";"
            End If
        Next
    Next

    p = home & "\.tmp\bundled-marketplaces\openai-bundled\.materialization-key"
    If fso.FileExists(p) Then
        Dim f
        Set f = fso.OpenTextFile(p, 1)
        s = s & "|" & f.ReadAll
        f.Close
    End If

    Signature = s
End Function
