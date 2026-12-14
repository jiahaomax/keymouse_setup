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
    if($t.version -eq 3 -and ($t.images -isnot [Collections.IDictionary] -or $t.images.Count -ne 4 -or
        $t.palettes.Count -ne 2 -or $t.art.Count -or $folder -eq 'default')) {throw "Invalid illustrated theme $file"}
    if (!(($t.Count -eq 9 -and $t.version -eq 2) -or ($t.Count -eq 10 -and $t.version -eq 3)) -or $t.id -cne $folder -or $t.id -cnotmatch '^[a-z][a-z0-9-]{0,39}$' -or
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

function Get-ThemePicture([string]$Encoded,[string]$Key,[int]$Width) {
    if (!$Encoded -or $Encoded.Length -gt 3MB -or $Encoded -cnotmatch '^[a-zA-Z0-9+/]+={0,2}$') {throw "Invalid $Key"}
    $jpeg=$Key -in 'day','night'
    $raw=[Convert]::FromBase64String($Encoded)
    if($raw.Length -lt 32 -or $raw.Length -gt 2MB -or
       ($jpeg -and ($raw[0] -ne 255 -or $raw[1] -ne 216 -or $raw[-2] -ne 255 -or $raw[-1] -ne 217)) -or
       (!$jpeg -and [BitConverter]::ToString($raw,0,8) -ne '89-50-4E-47-0D-0A-1A-0A')) {throw "Invalid $Key format"}
    $inputStream=[IO.MemoryStream]::new($raw,$false)
    $output=[IO.MemoryStream]::new()
    $source=$null;$target=$null;$g=$null
    try {
        $source=[Drawing.Image]::FromStream($inputStream,$false,$false)
        $w=$source.Width;$h=$source.Height
        if($w -lt 64 -or $h -lt 64 -or $w -gt 2560 -or $h -gt 1600 -or ($jpeg -and $h -gt $w) -or
           ($Key -eq 'stickers' -and ($w -ne $h -or $w%4 -or $w -gt 1280)) -or
           ($Key -eq 'portrait' -and ($w -gt 1024 -or $h -gt 1024))) {throw "Invalid $Key dimensions"}
        $width=[Math]::Min($width,$w)
        $height=[int][Math]::Round($width*$h/$w)
        if($height -lt 64){$width=[int][Math]::Ceiling($w*64/$h);$height=64}
        $target=[Drawing.Bitmap]::new($width,$height)
        $g=[Drawing.Graphics]::FromImage($target)
        $g.InterpolationMode='HighQualityBicubic'
        $g.PixelOffsetMode='Half'
        $g.DrawImage($source,0,0,$width,$height)
        $format=if($jpeg){[Drawing.Imaging.ImageFormat]::Jpeg}else{[Drawing.Imaging.ImageFormat]::Png}
        $target.Save($output,$format)
        return ,$output.ToArray()
    } finally {
        foreach($part in $g,$target,$source,$inputStream,$output){if($part){$part.Dispose()}}
    }
}
function New-Sample($t,[string]$images) {
    $small=[ordered]@{}
    foreach($slot in 'day','night','stickers','portrait'){
        $width=switch($slot){'stickers'{192};'portrait'{160};default{512}}
        $small[$slot]=[Convert]::ToBase64String((Get-ThemePicture $t.images[$slot] $slot $width))
        if($slot -in 'day','night'){
            $name=if($slot -eq 'day'){'02-day.jpg'}else{'03-night.jpg'}
            $path=Join-Path $images $name
            Assert-Ordinary $path
            [IO.File]::WriteAllBytes($path,(Get-ThemePicture $t.images[$slot] $slot 1200))
        }
    }
    $sample=[ordered]@{}
    foreach($key in $t.Keys){$sample[$key]=$t[$key]}
    $sample.images=$small
    $path=Join-Path $images 'preview.json'
    $json=ConvertTo-Json -InputObject $sample -Depth 8 -Compress
    if([Text.Encoding]::UTF8.GetByteCount($json) -ge 512KB){throw 'Preview too large'}
    Write-Doc $path $json
    return [ordered]@{name='preview.json';size=(Get-Item -LiteralPath $path).Length;sha256=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()}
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
            $amber=$theme.id -eq 'default' -and $p.name -eq '琥珀纸'
            $button=if($amber){'#FFB131'}else{$p.accent}
            $on=if($amber){$p.ink}elseif((Get-Luminance (Get-Color $p.accent)) -gt .179){'#000000'}else{'#FFFFFF'}
            Box $p.panel 0 0 238 540
            Box $button 27 38 32 32 9
            Box $on 34 51 7 12 2
            Box $on 44 45 7 12 2
            Caption 'Keymouse' 66 33 26 $p.ink $true
            $nav=if($cjk){'我的设备','配对新电脑','设置'}else{'My devices','Pair device','Settings'}
            Caption $nav[0] 26 108 22 $p.ink $true
            Box $p.paper 14 158 210 48 8
            Caption $(if($cjk){'书房电脑'}else{'Desktop'}) 28 166 21 $p.ink
            Caption $nav[1] 25 418 22 $p.ink
            Caption $nav[2] 25 477 22 $p.muted
            $title=if($cjk){$theme.title}else{'Keymouse'}
            Caption $title 282 44 34 $p.ink $true 620
            Caption $(if($cjk){$p.name}else{"$($theme.palettes.Count) colors"}) 284 99 21 $p.muted
            Box $p.panel 286 155 626 280 12
            if($theme.version -eq 3) {
                foreach($key in 'day','portrait'){
                    $bytes=[Convert]::FromBase64String($theme.images[$key])
                    $mem=[IO.MemoryStream]::new($bytes,$false)
                    $resources.Add($mem)
                    $pic=[Drawing.Image]::FromStream($mem)
                    $resources.Add($pic)
                    $state=$g.Save()
                    if($key -eq 'day'){
                        $g.SetClip([Drawing.Rectangle]::new(286,155,626,280))
                        $scale=[Math]::Max(626/$pic.Width,280/$pic.Height)
                        $pw=[int]($pic.Width*$scale);$ph=[int]($pic.Height*$scale)
                        $g.DrawImage($pic,[int](286+(626-$pw)*.6),[int](155+(280-$ph)*.4),$pw,$ph)
                    } else {
                        $scale=[Math]::Min(200/$pic.Width,166/$pic.Height)
                        $pw=[int]($pic.Width*$scale);$ph=[int]($pic.Height*$scale)
                        $g.DrawImage($pic,[int](119-$pw/2),(398-$ph),$pw,$ph)
                    }
                    $g.Restore($state)
                }
            }
            if($theme.version -eq 2) {
                if($theme.art.Count) {
                    $state=$g.Save()
                    $g.TranslateTransform(42,221)
                    $g.ScaleTransform(.85,.85)
                    foreach($op in $theme.art) {
                        $b=Brush $p[$op[1]]
                        if($op[0] -eq 'oval'){$g.FillEllipse($b,$op[2],$op[3],$op[4],$op[5]);continue}
                        $points=[Drawing.PointF[]]@(for($j=2;$j -lt $op.Count;$j+=2){[Drawing.PointF]::new($op[$j],$op[$j+1])})
                        if($op[0] -eq 'polygon'){$g.FillPolygon($b,$points)}else{$pen=[Drawing.Pen]::new($b,1);$resources.Add($pen);$g.DrawLines($pen,$points)}
                    }
                    $g.Restore($state)
                }
                $dark=if((Get-Luminance (Get-Color $p.ink)) -lt .179){$p.ink}else{$p.panel}
                Box $dark 286 155 626 280 12
                $text=if($dark -eq $p.ink){$p.paper}else{$p.ink}
                Caption $(if($cjk){'书房电脑'}else{'Desktop'}) 329 227 31 $text $true 320
                Caption $(if($cjk){'在线   ·   局域网'}else{'Online   /   LAN'}) 331 281 19 $text
                Box $text 739 243 98 68 7
                Box $dark 744 248 88 58 4
                Box $text 783 310 10 15
                Box $text 759 324 58 5 2
                Box $button 795 278 67 46 6
                Box $dark 800 283 57 36 2
                Box $button 787 324 83 5 2
            }
            $x=if($theme.version -eq 3){326}else{332}
            $buttonY=if($theme.version -eq 3){286}else{332}
            Box $button $x $buttonY 218 52 10
            Caption $(if($cjk){'请求查看画面   →'}else{'Request view   →'}) ($x+27) ($buttonY+9) 21 $on $true 185
            $keys='paper','panel','ink','muted','accent'
            for($i=0;$i -lt $keys.Count;$i++){
                $x=286+$i*128
                Box $p.muted $x 463 106 34 8
                Box $p[$keys[$i]] ($x+1) 464 104 32 8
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
$index=@('# Keymouse 主题库','','<!-- keymouse-generated -->','','在 Keymouse 的「设置 → 通用 → 外观与主题 → 预览主题」中选择一套主题，再选择其中的配色。每个文件夹是一套主题。更新时上传版本号更高的包，目录会自动采用最新版。','')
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
            foreach($suffix in 'images/01-home.png','images/02-palettes.png','images/02-day.jpg','images/03-night.jpg','images/preview.json','thumbnail.jpg','README.md'){
                $oldPath=Join-Path $folder.FullName $suffix
                Assert-Ordinary $oldPath
                if(Test-Path -LiteralPath $oldPath -PathType Leaf){Remove-Item -LiteralPath $oldPath}
            }
        }
        continue
    }
    # Retain previous releases on GitHub, but publish a single listing for each ID.
    $versions=@{}
    foreach($candidate in $packages){
        Assert-Ordinary $candidate.FullName
        if($candidate.Name -cnotmatch "^Keymouse-$id-([0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4})\.keymousetheme$" -or $candidate.Length -gt 6MB) {throw "Invalid package under $id"}
        $v=[Version]$Matches[1]
        if($versions.ContainsKey($v)){throw "Ambiguous release under $id"}
        $versions[$v]=$candidate
    }
    $file=$versions[($versions.Keys|Sort-Object -Descending|Select-Object -First 1)]
    Assert-Ordinary $file.FullName
    $t=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true)) | ConvertFrom-Json -AsHashtable -Depth 8
    if ($t.version -eq 2 -and $file.Length -gt 32KB) {throw 'Color package exceeds 32 KiB'}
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
    $preview=$null
    $entries=@('01-home.png','02-palettes.png')
    if($t.version -eq 3) {
        $preview=New-Sample $t $images
        $entries+='02-day.jpg','03-night.jpg'
        Assert-Ordinary $cover
        [IO.File]::WriteAllBytes($cover,(Get-ThemePicture $t.images.day 'day' 360))
    } else {
        New-Picture $t $cover 'thumbnail'
        $guide=Join-Path $folder.FullName 'README.md'
        Assert-Ordinary $guide
        if((Test-Path -LiteralPath $guide) -and [IO.File]::ReadAllText($guide).Contains('<!-- keymouse-generated -->')){
            foreach($old in '02-day.jpg','03-night.jpg','preview.json'){
                $path=Join-Path $images $old
                Assert-Ordinary $path
                if(Test-Path -LiteralPath $path -PathType Leaf){Remove-Item -LiteralPath $path}
            }
        }
    }
    New-Picture $t (Join-Path $images '01-home.png') 'home'
    New-Picture $t (Join-Path $images '02-palettes.png') 'palettes'
    $names=($t.palettes | ForEach-Object { $_.name }) -join '、'
    $description=@("# $($t.title)",'','<!-- keymouse-generated -->','',"开发者：$($t.author)",'',"更新日期：$changed　·　版本 $($t.release)",'',$t.description,'',"## 配色（$($t.palettes.Count) 种）",'',$names,'',"[$($file.Name)]($($file.Name))",'','![主题预览](images/01-home.png)','','![配色一览](images/02-palettes.png)')
    if($preview) { $description+=@('','![日间](images/02-day.jpg)','','![夜间](images/03-night.jpg)') }
    Write-Doc (Join-Path $folder.FullName 'README.md') ($description -join [char]10)
    $index+=@("## [$($t.title)]($id/)",'',"开发者：$($t.author)　·　$changed　·　$($t.palettes.Count) 种配色",'',"[![预览 $($t.title)]($id/thumbnail.jpg)]($id/)",'',$t.description,'')
    $gallery=@(foreach ($name in $entries) {
        $image=Get-Item -LiteralPath (Join-Path $images $name)
        [ordered]@{name=$name;size=$image.Length;sha256=(Get-FileHash -LiteralPath $image.FullName).Hash.ToLowerInvariant()}
    })
    $record=[ordered]@{
        type='file';folder=$id;name=$file.Name;size=$file.Length;sha=$blob;title=$t.title;release=$t.release
        author=$t.author;updated=$changed;description=$t.description;palettes=@($t.palettes|ForEach-Object {$_.name})
        sha256=(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
        thumbnailSha256=(Get-FileHash -LiteralPath $cover).Hash.ToLowerInvariant()
        images=$gallery
    }
    if($preview){$record.preview=$preview}
    $records.Add($record)
}
$catalog=[ordered]@{format=2;revision=$(if($offline){'local'}else{git log -1 --format=%H -- 'themes/*/*.keymousetheme' '.github/scripts/Build-ThemeCatalog.ps1'});repository=$(if($offline){'local'}else{$repo});themes=$records.ToArray()}
$json=ConvertTo-Json -InputObject $catalog -Depth 10
if([Text.Encoding]::UTF8.GetByteCount($json) -gt 512KB-4){throw 'Catalog too large'}
Write-Doc $catalogFile $json
Write-Doc (Join-Path $root 'README.md') ($index -join [char]10)
Write-Output "Generated $($records.Count) Keymouse theme entries."
