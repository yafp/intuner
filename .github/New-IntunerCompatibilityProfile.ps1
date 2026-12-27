#requires -Version 7.6

[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$OutFile
)

$ErrorActionPreference = 'Stop'
$profileWarnings = @()
New-PSCompatibilityProfile -OutFile $OutFile -WarningAction Continue -WarningVariable profileWarnings -ErrorAction Stop | Out-Null

foreach ($profileWarning in $profileWarnings) {
	$message = $profileWarning.Message
	$pattern = "(?s)^Microsoft\.PowerShell\.CrossCompatibility\.CompatibilityAnalysisException: Unable to load PSHOME DLL at path '([^']+)'\s+---> System\.BadImageFormatException:"
	if ($message -notmatch $pattern) {
		throw "Compatibility profile collection reported an unexpected warning: $message"
	}

	$dllPath = [System.IO.Path]::GetFullPath($Matches[1])
	if ([System.IO.Path]::GetDirectoryName($dllPath) -ne $PSHOME -or [System.IO.Path]::GetExtension($dllPath) -ne '.dll') {
		throw "Compatibility profile collection reported an unexpected DLL: $dllPath"
	}

	# The collector attempts to load native PSHOME DLLs as managed assemblies.
	$stream = [System.IO.File]::OpenRead($dllPath)
	try {
		$reader = [System.Reflection.PortableExecutable.PEReader]::new($stream)
		try {
			if ($reader.HasMetadata) {
				throw "Compatibility profile collection could not load managed DLL: $dllPath"
			}
		}
		finally { $reader.Dispose() }
	}
	finally { $stream.Dispose() }
}

if (-not (Test-Path -LiteralPath $OutFile -PathType Leaf)) {
	throw 'The analyzer compatibility profile was not generated.'
}
