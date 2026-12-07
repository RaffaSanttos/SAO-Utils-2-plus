param([string]$Out)
Add-Type -AssemblyName System.Drawing
$W = 280; $H = 300
$bmp = New-Object Drawing.Bitmap $W, $H
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.TextRenderingHint = 'AntiAliasGridFit'
function C($hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
function B($hex) { New-Object Drawing.SolidBrush (C $hex) }

$g.Clear([Drawing.Color]::Transparent)
# panel
$g.FillRectangle((B "#101419"), 4, 4, $W - 8, $H - 8)
$g.DrawRectangle((New-Object Drawing.Pen (C "#4FC3F7"), 1), 4, 4, $W - 9, $H - 9)

$fTitle = New-Object Drawing.Font "Segoe UI", 15, ([Drawing.FontStyle]::Bold)
$fBig = New-Object Drawing.Font "Segoe UI", 20, ([Drawing.FontStyle]::Bold)
$fSmall = New-Object Drawing.Font "Segoe UI", 7
$fLabel = New-Object Drawing.Font "Segoe UI", 7, ([Drawing.FontStyle]::Bold)

$g.DrawString("MEMÓRIA", $fTitle, (B "#ECEFF1"), 14, 12)
$g.DrawString("203 processos · 3.838 threads", $fSmall, (B "#90A4AE"), 16, 38)
$g.DrawString("73%", $fBig, (B "#4FC3F7"), 200, 8)

# gauges
function Bar($x, $y, $w, $h, $ratio, $color) {
    $g.FillRectangle((B "#263238"), $x, $y, $w, $h)
    $g.FillRectangle((B $color), $x, $y, [int]($w * $ratio), $h)
}
$g.DrawString("RAM", $fLabel, (B "#90A4AE"), 14, 56); Bar 46 59 80 6 0.73 "#4FC3F7"
$g.DrawString("COMMIT", $fLabel, (B "#90A4AE"), 140, 56); Bar 186 59 80 6 0.49 "#4FC3F7"

# tabs
$tabs = "Resumo", "Processos", "Histórico", "Hardware"
for ($i = 0; $i -lt 4; $i++) {
    $x = 14 + $i * 63
    $g.FillRectangle((B ($(if ($i -eq 1) { "#1E3A4A" } else { "#161C22" }))), $x, 74, 60, 16)
    $g.DrawString($tabs[$i], $fSmall, (B ($(if ($i -eq 1) { "#4FC3F7" } else { "#90A4AE" }))), $x + 6, 76)
}

# alert
$g.FillRectangle((B "#2A2414"), 14, 96, 252, 16)
$g.DrawRectangle((New-Object Drawing.Pen (C "#FFB300"), 1), 14, 96, 251, 15)
$g.DrawString("• NERvService.exe cresceu +308 MB em 3 min.", $fSmall, (B "#ECEFF1"), 18, 98)

# process rows
$rows = @(
    @("cod22-cod.exe", "14,11 GB", "5,43 GB", "+259 MB", "#FF5252", 1.0),
    @("claude.exe", "1,43 GB", "1,38 GB", "-14 MB", "#546E7A", 0.25),
    @("steamwebhelper.exe", "1,19 GB", "699 MB", "-32 MB", "#546E7A", 0.2),
    @("msedgewebview2.exe", "632 MB", "191 MB", "+9 MB", "#546E7A", 0.12),
    @("svchost.exe", "629 MB", "1,11 GB", "-3 MB", "#546E7A", 0.12),
    @("NERvService.exe", "320 MB", "66 MB", "+308 MB", "#FF5252", 0.07)
)
$g.DrawString("NOME", $fLabel, (B "#546E7A"), 16, 118)
$g.DrawString("COMMIT", $fLabel, (B "#4FC3F7"), 150, 118)
$g.DrawString("RAM", $fLabel, (B "#546E7A"), 205, 118)
$g.DrawString("5 MIN", $fLabel, (B "#546E7A"), 236, 118)
$y = 132
foreach ($r in $rows) {
    $g.DrawString("▸ " + $r[0], $fSmall, (B "#ECEFF1"), 16, $y)
    $g.DrawString($r[1], $fLabel, (B "#ECEFF1"), 150, $y)
    $g.DrawString($r[2], $fSmall, (B "#90A4AE"), 200, $y)
    $g.DrawString($r[3], $fSmall, (B $r[4]), 234, $y)
    $g.FillRectangle((B "#2E6E8E"), 16, $y + 14, [int](250 * $r[5]), 2)
    $y += 21
}

# mini chart
$pen = New-Object Drawing.Pen (C "#4FC3F7"), 1.5
$pen2 = New-Object Drawing.Pen (C "#FFB300"), 1.5
$pts = @(); $pts2 = @()
for ($i = 0; $i -le 25; $i++) {
    $pts += New-Object Drawing.PointF (14 + $i * 10), (288 - 14 - 6 * [Math]::Sin($i / 3.0))
    $pts2 += New-Object Drawing.PointF (14 + $i * 10), (288 - 4 - 3 * [Math]::Cos($i / 4.0))
}
$g.DrawLines($pen2, [Drawing.PointF[]]$pts2)
$g.DrawLines($pen, [Drawing.PointF[]]$pts)

$g.Dispose()
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
"salvo: $Out"
