# Opens Liked Songs in the Spotify desktop app and presses its "Play Liked Songs" button through
# Windows UI Automation (the spotify: link alone only opens the page, it doesn't start playback).
# Exit codes: 0 = playing, 2 = no Spotify window, 3 = play button not found.
param([int]$TimeoutSeconds = 45)
$ErrorActionPreference = 'Stop'
try { Start-Process 'spotify:collection:tracks' } catch { exit 2 }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [Windows.Automation.AutomationElement]
$isButton = New-Object Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [Windows.Automation.ControlType]::Button)
$play = '^Play Liked Songs$|^Lieblingssongs (abspielen|wiedergeben)$'
$pause = '^Pause Liked Songs$|^Lieblingssongs (pausieren|anhalten)$'
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$sawWindow = $false
while ((Get-Date) -lt $deadline) {
    $app = Get-Process Spotify -ErrorAction SilentlyContinue | Where-Object MainWindowTitle | Select-Object -First 1
    if ($app) {
        $sawWindow = $true
        try {
            foreach ($b in $AE::FromHandle($app.MainWindowHandle).FindAll('Descendants', $isButton)) {
                $name = $b.Current.Name
                if ($name -match $pause) { exit 0 }  # already playing
                if ($name -match $play) {
                    $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                    exit 0
                }
            }
        } catch { }  # the page is still loading and elements vanish: look again
    }
    Start-Sleep -Milliseconds 300
}
if ($sawWindow) { exit 3 } else { exit 2 }
