@{
	IncludeDefaultRules = $true
    IncludeRules = @('*')
    Rules = @{
        PSAlignAssignmentStatement = @{ Enable = $false }
        PSAvoidExclaimOperator = @{ Enable = $true }
        PSAvoidLongLines = @{ Enable = $false }
        PSAvoidSemicolonsAsLineTerminators = @{ Enable = $true }
        PSAvoidUsingDoubleQuotesForConstantString = @{ Enable = $true }
        PSPlaceCloseBrace = @{ Enable = $true; IgnoreOneLineBlock = $true }
        PSPlaceOpenBrace = @{ Enable = $true; IgnoreOneLineBlock = $true }
        PSUseCompatibleCommands = @{ Enable = $true; TargetProfiles = @('intuner-windows-ps76') }
        PSUseCompatibleSyntax = @{ Enable = $true; TargetVersions = @('7.6') }
        PSUseCompatibleTypes = @{ Enable = $true; TargetProfiles = @('intuner-windows-ps76') }
        PSUseConsistentIndentation = @{ Enable = $true; Kind = 'space'; IndentationSize = 4; PipelineIndentation = 'None' }
        PSUseConsistentParameterSetName = @{ Enable = $true }
        PSUseConsistentParametersKind = @{ Enable = $true; ParametersKind = 'ParamBlock' }
        PSUseConsistentWhitespace = @{ Enable = $true }
        PSUseConstrainedLanguageMode = @{ Enable = $false }
        PSUseCorrectCasing = @{ Enable = $true }
        PSUseSingleValueFromPipelineParameter = @{ Enable = $true }
    }
}
