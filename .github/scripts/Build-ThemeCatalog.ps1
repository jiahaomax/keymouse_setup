# Run in the public Keymouse distribution repository. Only declarative theme files are read.
param([string]$LocalRoot)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Add-Type -AssemblyName System.Drawing
$repo = 'jiahaomax/keymouse_setup'
$offline = !!$LocalRoot
if (!$offline) { $LocalRoot = Join-Path $PWD 'themes' }
$root = [IO.Path]::GetFullPath($LocalRoot)
function Assert-Ordinary([string]$Path) {
    if ([IO.Path]::GetFullPath($Path) -ne $root -and ![IO.Path]::GetFullPath($Path).StartsWith($root + [IO.Path]::DirectorySeparatorChar)) { throw 'Invalid theme path' }
    $node = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($node -and ($node.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Link refused at $Path" }
}
function Write-Doc([string]$Path,[string]$Content) {
    Assert-Ordinary $Path
    if ($Path.EndsWith('README.md') -and (Test-Path -LiteralPath $Path) -and
        ![IO.File]::ReadAllText($Path).Contains('<!-- keymouse-generated -->')) {
        throw 'A hand-written README is already present. Move its text into the package before generating.'
    }
    [IO.File]::WriteAllText($Path,$Content.TrimEnd().Replace([string][char]13,'')+[char]10,[Text.UTF8Encoding]::new($false))
}
function Get-Color([string]$Hex) {
    if ($Hex -cnotmatch '^#[0-9A-Fa-f]{6}$') { throw "Invalid color $Hex" }
    return [Drawing.ColorTranslator]::FromHtml($Hex)
}
function Get-Luminance($Color) {
    $v = @($Color.R,$Color.G,$Color.B) | ForEach-Object { $n=$_/255.0; if($n -le 0.04045){$n/12.92}else{[Math]::Pow(($n+0.055)/1.055,2.4)} }
    return .2126*$v[0] + .7152*$v[1] + .0722*$v[2]
}
function Test-Theme($t, $folder, $file) {
    if ($t.Count -ne 9 -or $t.version -ne 2 -or $t.id -cne $folder -or $t.id -cnotmatch '^[a-z][a-z0-9-]{0,39}$' -or
        $t.release -cnotmatch '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$' -or $file -cne "Keymouse-$folder-$($t.release).keymousetheme" -or
        $t.title -cnotmatch '^[a-zA-Z0-9_\u3400-\u9fff ·-]{1,48}$' -or $t.title.Trim() -cne $t.title -or
        $t.author -cnotmatch '^[a-zA-Z0-9_\u3400-\u9fff ·-]{1,48}$' -or $t.author.Trim() -cne $t.author -or
        $t.description -isnot [string] -or $t.description.Length -notin 1..240 -or
        $t.description -match '[\p{Cc}\p{Cf}<>\[\]|\x60*_\\]' -or
        $t.date -cnotmatch '^\d{4}-\d{2}-\d{2}$' -or $t.palettes -isnot [array] -or $t.palettes.Count -notin 1..16 -or
        $t.art -isnot [array] -or $t.art.Count -gt 96) { throw "Invalid theme package $file" }
    [void][DateTime]::ParseExact($t.date,'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
    $names=@{}
    $themeKeys=@('paper','panel','ink','muted','accent')
    if ($t.art.Count) { $themeKeys += 'sun','ridge','detail' }
    foreach($p in $t.palettes) {
        if($p.Count -ne ($themeKeys.Count+1) -or $p.name -cnotmatch '^[a-zA-Z0-9_\u3400-\u9fff ·-]{1,48}$' -or
           $p.name.Trim() -cne $p.name -or $names.ContainsKey($p.name)) {throw 'Invalid or duplicate palette name'}
        $names[$p.name]=$true
        $l=@{}
        foreach($key in $themeKeys) { $l[$key]=Get-Luminance (Get-Color $p[$key]) }
        foreach($bg in 'paper','panel'){ foreach($fg in 'ink','muted','accent') {
            $min = if($fg -eq 'accent'){3}else{4.5}
            if (([Math]::Max($l[$bg],$l[$fg])+.05)/([Math]::Min($l[$bg],$l[$fg])+.05) -lt $min){throw "Insufficient contrast in $($p.name)"}
        }}
    }
    foreach ($shape in $t.art) {
        if ($shape -isnot [array] -or $shape.Count -lt 6 -or $shape.Count -gt 98 -or $shape.Count%2 -or
            $shape[0] -cnotin 'line','oval','polygon' -or $shape[1] -cnotin $themeKeys -or
            ($shape[0] -eq 'oval' -and $shape.Count -ne 6) -or ($shape[0] -eq 'polygon' -and $shape.Count -lt 8)) {throw 'Invalid illustration primitive'}
        for($k=2;$k -lt $shape.Count;$k++) {
            if ($shape[$k] -isnot [long] -or $shape[$k] -lt 0 -or $shape[$k] -gt (180+20*($k%2))) {throw 'Invalid illustration point'}
        }
    }
}

function New-Picture($theme,[string]$Target,[string]$Mode) {
    Assert-Ordinary $Target
    $h=if($Mode -eq 'palettes'){[int]([Math]::Ceiling($theme.palettes.Count/2)*96+104)}else{540}
    $s=if($Mode -eq 'thumbnail'){1/3.0}else{1.0}
    $canvas=[Drawing.Bitmap]::new([int](960*$s),[int]($h*$s))
    $g=[Drawing.Graphics]::FromImage($canvas)
    $g.ScaleTransform($s,$s)
    $g.SmoothingMode='AntiAlias'
    $g.TextRenderingHint='AntiAliasGridFit'
    $p=$theme.palettes[0]
    $resources=[Collections.Generic.List[IDisposable]]::new()
    function Brush($value) {
        $b=[Drawing.SolidBrush]::new((Get-Color $value))
        $resources.Add($b)
        $b
    }
    function Box($c,$x,$y,$w,$height,$radius=0) {
        $b=Brush $c
        if (!$radius) { $g.FillRectangle($b,$x,$y,$w,$height); return }
        $a=[Drawing.Drawing2D.GraphicsPath]::new()
        $resources.Add($a)
        $d=2*$radius
        $a.AddArc($x,$y,$d,$d,180,90)
        $a.AddArc(($x+$w-$d),$y,$d,$d,270,90)
        $a.AddArc(($x+$w-$d),($y+$height-$d),$d,$d,0,90)
        $a.AddArc($x,($y+$height-$d),$d,$d,90,90)
        $a.CloseFigure()
        $g.FillPath($b,$a)
    }
    $cjk=[Drawing.FontFamily]::Families.Name -contains 'Microsoft YaHei UI'
    function Caption([string]$text,$x,$y,$size,$c,$bold=$false,$limit=580) {
        $style=if($bold){[Drawing.FontStyle]::Bold}else{[Drawing.FontStyle]::Regular}
        $face=if($cjk){'Microsoft YaHei UI'}else{'Segoe UI'}
        $f=[Drawing.Font]::new($face,[single]$size,$style,[Drawing.GraphicsUnit]::Pixel)
        $resources.Add($f)
        $format=[Drawing.StringFormat]::new()
        $resources.Add($format)
        $format.Trimming='EllipsisCharacter'
        $format.FormatFlags='NoWrap'
        $g.DrawString($text,$f,(Brush $c),[Drawing.RectangleF]::new($x,$y,$limit,($size*1.8)),$format)
    }
    try {
        $g.Clear((Get-Color $p.paper))
        if($Mode -eq 'palettes') {
            $heading = if($cjk){"$($theme.title)   /   $($theme.palettes.Count) 种配色"}else{"Keymouse    /    $($theme.palettes.Count) palettes"}
            Caption $heading 30 22 26 $p.ink $true 890
            for($i=0;$i -lt $theme.palettes.Count;$i++) {
                $q=$theme.palettes[$i];$x=30+($i%2)*458;$y=77+[int][Math]::Floor($i/2)*96
                Box $q.panel $x $y 442 80 13
                $label=if($cjk){$q.name}else{'#'+($i+1)}
                Caption $label ($x+18) ($y+25) 21 $q.ink $true 153
                $k=0
                foreach($key in 'paper','panel','ink','muted','accent'){
                    $a=$x+174+50*$k
                    Box $q.muted $a ($y+20) 40 40 9
                    Box $q[$key] ($a+1) ($y+21) 38 38 8
                    $k++
                }
            }
        } else {
            $on=if((Get-Luminance (Get-Color $p.accent)) -gt .179){'#000000'}else{'#FFFFFF'}
            Box $p.panel 0 0 238 540
            Box $p.accent 27 45 14 23 4
            Box $p.accent 44 38 14 23 4
            Caption 'Keymouse' 66 33 26 $p.ink $true
            $nav=if($cjk){'工作台','输入','设置'}else{'Workspace','Input','Settings'}
            Box $p.accent 18 112 202 49 11
            Caption $nav[0] 39 121 22 $on $true
            Caption $nav[1] 39 184 22 $p.muted
            Caption $nav[2] 39 247 22 $p.muted
            if($theme.art.Count) {
                $state=$g.Save()
                $g.TranslateTransform(0,276)
                $g.ScaleTransform(1.3222,1.3222)
                foreach($op in $theme.art) {
                    $b=Brush $p[$op[1]]
                    if($op[0] -eq 'oval'){ $g.FillEllipse($b,$op[2],$op[3],$op[4],$op[5]); continue }
                    $points=[Drawing.PointF[]]@(for($j=2;$j -lt $op.Count;$j+=2){[Drawing.PointF]::new($op[$j],$op[$j+1])})
                    if($op[0] -eq 'polygon'){$g.FillPolygon($b,$points)}else{$pen=[Drawing.Pen]::new($b,1);$resources.Add($pen);$g.DrawLines($pen,$points)}
                }
                $g.Restore($state)
            }
            $title=if($cjk){$theme.title}else{'Keymouse'}
            $note=if($cjk){"$($theme.palettes.Count) 种配色   /   $($p.name)"}else{"$($theme.palettes.Count) color options"}
            Caption $title 284 38 38 $p.ink $true 620
            Caption $note 287 98 23 $p.muted
            Box $p.panel 288 166 620 198 19
            Box $p.accent 333 222 107 69 9
            Box $p.panel 339 228 95 57 4
            Box $p.accent 381 290 10 13
            Box $p.accent 362 302 48 6 3
            Box $p.ink 398 258 66 44 5
            Box $p.paper 403 263 56 34 2
            Box $p.ink 392 301 78 6 2
            $device=if($cjk){'我的电脑'}else{'My computer'}
            $status=if($cjk){'已连接   ·   局域网'}else{'Connected   /   LAN'}
            Caption $device 510 215 29 $p.ink $true
            Caption $status 511 269 22 $p.muted
            $k=0
            foreach($key in 'paper','panel','ink','muted','accent'){
                $x=288+$k*127
                Box $p.muted $x 415 110 54 11
                Box $p[$key] ($x+1) 416 108 52 10
                $k++
            }
        }
        $format=if($Mode -eq 'thumbnail'){[Drawing.Imaging.ImageFormat]::Jpeg}else{[Drawing.Imaging.ImageFormat]::Png}
        $canvas.Save($Target,$format)
    } finally {
        foreach($resource in $resources) { $resource.Dispose() }
        $g.Dispose()
        $canvas.Dispose()
    }
}

Assert-Ordinary $root
[void][IO.Directory]::CreateDirectory($root)
$catalogFile=Join-Path $root 'catalog.json'
Assert-Ordinary $catalogFile
$records=[Collections.Generic.List[object]]::new()
$index=@('# Keymouse 主题库','','<!-- keymouse-generated -->','','在 Keymouse 的「设置 → 预览主题」中选择一套主题，再选择其中的配色。每个文件夹是一套主题，更新时替换其中的主题包即可。','')
$folders=@(Get-ChildItem -LiteralPath $root -Directory -Force | Sort-Object Name)
if($folders.Count -gt 100 -or (Get-ChildItem -LiteralPath $root -File -Filter '*.keymousetheme')) { throw 'Use themes/<id>/Keymouse-<id>-<version>.keymousetheme (up to 100 themes).' }
foreach ($folder in $folders) {
    $id=$folder.Name
    if($id -cnotmatch '^[a-z][a-z0-9-]{0,39}$'){throw 'Invalid folder'}
    Assert-Ordinary $folder.FullName
    $images=Join-Path $folder.FullName 'images'
    Assert-Ordinary $images
    $packages=@(Get-ChildItem -LiteralPath $folder.FullName -Filter '*.keymousetheme' -File -Force)
    if (!$packages.Count) {
        $guide=Join-Path $folder.FullName 'README.md'
        Assert-Ordinary $guide
        if ((Test-Path -LiteralPath $guide) -and [IO.File]::ReadAllText($guide).Contains('<!-- keymouse-generated -->')) {
            foreach($suffix in 'images/01-home.png','images/02-palettes.png','thumbnail.jpg','README.md'){
                $oldPath=Join-Path $folder.FullName $suffix
                Assert-Ordinary $oldPath
                if(Test-Path -LiteralPath $oldPath -PathType Leaf){Remove-Item -LiteralPath $oldPath}
            }
        }
        continue
    }
    if ($packages.Count -ne 1 -or $packages[0].Length -gt 32768) { throw "Expect one theme package under $id (32 KiB max)" }
    $file=$packages[0]
    Assert-Ordinary $file.FullName
    $t=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true)) | ConvertFrom-Json -AsHashtable -Depth 8
    Test-Theme $t $id $file.Name
    $path="themes/$id/$($file.Name)"
    $changed=$t.date
    $blob=git hash-object --no-filters -- $file.FullName
    if($blob -cnotmatch '^[0-9a-f]{40}$'){throw 'Invalid Git file ID'}
    if(!$offline) {
        if ((git rev-parse "HEAD:$path") -cne $blob) {throw "Checkout differs from source commit: $path"}
        $ts=[long](git log -1 --format=%ct -- $path)
        $changed=[DateTimeOffset]::FromUnixTimeSeconds($ts).ToOffset([TimeSpan]::FromHours(8)).ToString('yyyy-MM-dd')
    }
    [void][IO.Directory]::CreateDirectory($images)
    $cover=Join-Path $folder.FullName 'thumbnail.jpg'
    New-Picture $t $cover 'thumbnail'
    New-Picture $t (Join-Path $images '01-home.png') 'home'
    New-Picture $t (Join-Path $images '02-palettes.png') 'palettes'
    $names=($t.palettes | ForEach-Object { $_.name }) -join '、'
    $description=@("# $($t.title)",'','<!-- keymouse-generated -->','',"开发者：$($t.author)",'',"更新日期：$changed　·　版本 $($t.release)",'',$t.description,'',"## 配色（$($t.palettes.Count) 种）",'',$names,'',"[$($file.Name)]($($file.Name))",'','![主题预览](images/01-home.png)','','![配色一览](images/02-palettes.png)')
    Write-Doc (Join-Path $folder.FullName 'README.md') ($description -join [char]10)
    $index+=@("## [$($t.title)]($id/)",'',"开发者：$($t.author)　·　$changed　·　$($t.palettes.Count) 种配色",'',"[![预览 $($t.title)]($id/thumbnail.jpg)]($id/)",'',$t.description,'')
    $gallery=@(foreach ($name in '01-home.png','02-palettes.png') {
        $image=Get-Item -LiteralPath (Join-Path $images $name)
        [ordered]@{name=$name;size=$image.Length;sha256=(Get-FileHash -LiteralPath $image.FullName).Hash.ToLowerInvariant()}
    })
    $records.Add([ordered]@{
        type='file';folder=$id;name=$file.Name;size=$file.Length;sha=$blob;title=$t.title;release=$t.release
        author=$t.author;updated=$changed;description=$t.description;palettes=@($t.palettes|ForEach-Object {$_.name})
        sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
        thumbnailSha256=(Get-FileHash -LiteralPath $cover).Hash.ToLowerInvariant()
        images=$gallery
    })
}
$catalog=[ordered]@{format=2;repository=$(if($offline){'local'}else{$repo});themes=$records.ToArray()}
$json=ConvertTo-Json -InputObject $catalog -Depth 10
if([Text.Encoding]::UTF8.GetByteCount($json) -gt 512KB-4){throw 'Catalog too large'}
Write-Doc $catalogFile $json
Write-Doc (Join-Path $root 'README.md') ($index -join [char]10)
Write-Output "Generated $($records.Count) Keymouse theme entries."
