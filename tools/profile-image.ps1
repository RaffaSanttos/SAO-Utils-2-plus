param([string]$Out = "$PSScriptRoot\..\Packages\com.ramscan.toolkit\Images\profile-pc.png")
# Image for the launcher's user panel (SAO theme): a technical diagram of the PC (CPU in the
# middle, traces to RAM, GPU, disks and network) in the same grays as the theme's panel.
# The specs come from this PC; run again after changing hardware.
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'

$cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1)
$cpuName = ([string]$cpu.Name -replace '\((R|TM)\)', '' -replace ' CPU ', ' ' -replace '@.*$', '' -replace 'Intel |AMD ', '' -replace '\s+', ' ').Trim()
$cpuName = ($cpuName -replace '^Xeon ', '' -replace ' 0$', '')
$ram = [math]::Round((Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum / 1GB)
$gpu = ((Get-CimInstance Win32_VideoController | Select-Object -First 1).Name -replace '\((R|TM)\)', '' -replace 'AMD |NVIDIA |GeForce |Radeon | Series', '' -replace '\s+', ' ').Trim()
$disks = @(Get-CimInstance Win32_DiskDrive | Sort-Object Size)
function Size($b) { $g = $b / 1e9; if ($g -ge 1000) { '{0:0.#} TB' -f ($g / 1000) } else { '{0:0} GB' -f $g } }

$W = 210; $H = 210
$bmp = New-Object Drawing.Bitmap $W, $H
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.TextRenderingHint = 'AntiAliasGridFit'
$g.Clear([Drawing.Color]::Transparent)

$dark = [Drawing.Color]::FromArgb(255, 70, 70, 70)
$mid = [Drawing.Color]::FromArgb(255, 130, 130, 130)
$light = [Drawing.Color]::FromArgb(255, 205, 205, 205)
$penTrace = New-Object Drawing.Pen $mid, 1.6
$penDark = New-Object Drawing.Pen $dark, 2
$fChip = New-Object Drawing.Font "Consolas", 8, ([Drawing.FontStyle]::Bold)
$fNode = New-Object Drawing.Font "Consolas", 7, ([Drawing.FontStyle]::Bold)
$fSmall = New-Object Drawing.Font "Consolas", 6
$bDark = New-Object Drawing.SolidBrush $dark
$bMid = New-Object Drawing.SolidBrush $mid
$bLight = New-Object Drawing.SolidBrush $light
$center = New-Object Drawing.StringFormat
$center.Alignment = 'Center'; $center.LineAlignment = 'Center'

# chip with pins
$cx = 105; $cy = 100; $s = 56
for ($i = 0; $i -lt 7; $i++) {
    $p = $cx - $s / 2 + 6 + $i * 7.3
    $g.FillRectangle($bMid, $p, $cy - $s / 2 - 6, 3, 6)
    $g.FillRectangle($bMid, $p, $cy + $s / 2, 3, 6)
    $g.FillRectangle($bMid, $cx - $s / 2 - 6, $p - $cx + $cy, 6, 3)
    $g.FillRectangle($bMid, $cx + $s / 2, $p - $cx + $cy, 6, 3)
}
$g.FillRectangle($bLight, $cx - $s / 2, $cy - $s / 2, $s, $s)
$g.DrawRectangle($penDark, $cx - $s / 2, $cy - $s / 2, $s, $s)
$g.DrawRectangle((New-Object Drawing.Pen $mid, 1), $cx - $s / 2 + 6, $cy - $s / 2 + 6, $s - 12, $s - 12)
$g.DrawString("CPU", $fChip, $bDark, (New-Object Drawing.RectangleF ($cx - 30), ($cy - 16), 60, 14), $center)
$g.DrawString($cpuName, $fSmall, $bDark, (New-Object Drawing.RectangleF ($cx - 28), ($cy - 3), 56, 12), $center)
$g.DrawString(('{0}C/{1}T' -f $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors), $fSmall, $bDark, (New-Object Drawing.RectangleF ($cx - 28), ($cy + 8), 56, 12), $center)

# nodes: label, detail, x, y
$nodes = @(
    @("RAM", "$ram GB", 28, 30),
    @("GPU", $gpu, 182, 30),
    @("SSD", (Size $disks[0].Size), 22, 118),
    @("HDD", $(if ($disks.Count -gt 1) { Size $disks[-1].Size } else { "-" }), 188, 118),
    @("LAN", "Ethernet", 60, 188),
    @("OS", ("Win " + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentMajorVersionNumber), 150, 188)
)
foreach ($n in $nodes) {
    $x = $n[2]; $y = $n[3]
    # orthogonal trace: horizontal then vertical, ending at the chip edge
    $ex = [math]::Max($cx - $s / 2 - 6, [math]::Min($cx + $s / 2 + 6, $x))
    $ey = [math]::Max($cy - $s / 2 - 6, [math]::Min($cy + $s / 2 + 6, $y))
    if ($y -lt $cy - $s / 2 -or $y -gt $cy + $s / 2) {
        $g.DrawLines($penTrace, [Drawing.PointF[]]@((New-Object Drawing.PointF $x, $y), (New-Object Drawing.PointF $ex, $y), (New-Object Drawing.PointF $ex, $ey)))
    } else {
        $g.DrawLine($penTrace, $x, $y, $ex, $y)
    }
    $g.FillEllipse($bLight, $x - 11, $y - 11, 22, 22)
    $g.DrawEllipse($penDark, $x - 11, $y - 11, 22, 22)
    $g.DrawString($n[0], $fNode, $bDark, (New-Object Drawing.RectangleF ($x - 14), ($y - 6), 28, 12), $center)
    if ($n[1]) {
        $ty = $(if ($y -lt $cy) { $y + 13 } else { $y - 24 })
        $g.DrawString($n[1], $fSmall, $bDark, (New-Object Drawing.RectangleF ($x - 32), $ty, 64, 11), $center)
    }
}

New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
"saved: $Out"
