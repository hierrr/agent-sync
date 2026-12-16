' win-hidden.vbs -- run a command with NO visible window (no console flash) and wait for it.
'
' Usage:  wscript.exe //B //Nologo win-hidden.vbs <program> [arguments...]
'
' Task Scheduler jobs of agent-sync go through this file because starting
' powershell.exe / bash.exe / syncthing.exe directly (even with -WindowStyle Hidden)
' flashes a console window. WScript.Shell.Run with window style 0 creates the process
' hidden from the start. The exit code of the command is passed through.
'
' ASCII only on purpose, and no paths are written in this file: the program and its
' arguments (which may contain non-ASCII characters or spaces, e.g. a user folder name)
' arrive as arguments at run time.
Option Explicit

Dim sh, i, arg, cmd
If WScript.Arguments.Count = 0 Then WScript.Quit 2

Set sh = CreateObject("WScript.Shell")
cmd = ""
For i = 0 To WScript.Arguments.Count - 1
    arg = WScript.Arguments(i)
    If Len(arg) = 0 Or InStr(arg, " ") > 0 Then arg = Chr(34) & arg & Chr(34)
    If Len(cmd) > 0 Then cmd = cmd & " "
    cmd = cmd & arg
Next

WScript.Quit sh.Run(cmd, 0, True)
