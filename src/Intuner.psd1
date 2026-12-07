# Root module manifest and application metadata.
@{
    RootModule = 'Intuner.psm1'
    ModuleVersion = '0.4.20261207.134454'
    RequiredModules = @('Microsoft.Graph.Authentication')
    GUID = '3f1592e9-17c8-4c14-8f02-947113c4f7d8'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Start-Intuner')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        Intuner = @{
            Name = 'INTUNER'
            Description = 'Graph-based Intune reporter and helper'
        }
    }
}
