param(
    [string]$Source = "$PSScriptRoot\..\Dev\com.ramscan.widget.monitor",
    [string]$Out = "$PSScriptRoot\..\dist\Monitor de RAM.nvg"
)
# Builds the .nvg package: a ZIP with package.json at the root and forward-slash entry names.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$Source = (Resolve-Path $Source).Path
if (Test-Path $Out) { Remove-Item $Out -Confirm:$false }
$zip = [IO.Compression.ZipFile]::Open($Out, 'Create')
try {
    Get-ChildItem $Source -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($Source.Length + 1).Replace('\', '/')
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel)
    }
} finally { $zip.Dispose() }
"built: $Out ($((Get-Item $Out).Length) bytes)"
