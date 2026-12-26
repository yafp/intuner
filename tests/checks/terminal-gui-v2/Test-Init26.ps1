param([switch]$KeepOpen)

$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$outputType = $terminal.GetType('Terminal.Gui.Drivers.AnsiOutput', $true)
$modelType = $terminal.GetType('Terminal.Gui.App.AppModel', $true)
$inputType = $terminal.GetType('Terminal.Gui.Drivers.AnsiInput', $true)
$monitorType = $terminal.GetType('Terminal.Gui.Drivers.SizeMonitorImpl', $true)
$factoryType = $terminal.GetType('Terminal.Gui.Drivers.AnsiComponentFactory', $true)
$appType = $terminal.GetType('Terminal.Gui.App.ApplicationImpl', $true)
$output = [Activator]::CreateInstance($outputType, @([Enum]::Parse($modelType, 'FullScreen')))
$outputType.GetProperty('CaptureOutput').SetValue($output, $true)
$outputType.GetMethod('SetSize').Invoke($output, @(80, 25))
$input = [Activator]::CreateInstance($inputType)
$cts = [Threading.CancellationTokenSource]::new()
$inputType.GetProperty('ExternalCancellationTokenSource').SetValue($input, $cts)
$monitor = [Activator]::CreateInstance($monitorType, @($output))
$factory = [Activator]::CreateInstance($factoryType, @($input, $output, $monitor))
$ctor = $appType.GetConstructors([Reflection.BindingFlags]'Public,NonPublic,Instance') |
    Where-Object { $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IComponentFactory' } |
    Select-Object -First 1
if ($null -eq $ctor) { throw 'Application component-factory constructor not found.' }
$app = $ctor.Invoke(@($factory))
$appType.GetMethod('SetInstance', [Reflection.BindingFlags]'Public,NonPublic,Static').Invoke($null, @($app))
try {
    $appType.GetMethod('Init').Invoke($app, @('ansi')) | Out-Null
    if (-not $appType.GetProperty('Initialized').GetValue($app)) { throw 'Application failed to initialize.' }
    Write-Output 'Terminal.Gui 2.6.0 isolated ANSI application initialized.'
}
finally {
    if (-not $KeepOpen) {
        $cts.Cancel()
        $app.Dispose()
        $cts.Dispose()
    }
}
