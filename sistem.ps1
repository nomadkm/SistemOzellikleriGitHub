<#
  GitHub profil README'sindeki sistem tablosunu güncel tutar.
  Önizleme : powershell -ExecutionPolicy Bypass -File .\sistem.ps1 -Onizle
  Kurulum  : powershell -ExecutionPolicy Bypass -File .\sistem.ps1 -Kur
  Kaldırma : powershell -ExecutionPolicy Bypass -File .\sistem.ps1 -Kaldir
#>
param([switch]$Onizle, [switch]$Kur, [switch]$Kaldir)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Klasor  = Join-Path $env:LOCALAPPDATA 'SistemReadme'
$Ayar    = Join-Path $Klasor 'ayar.json'
$Cevre   = Join-Path $Klasor 'cevre.json'
$Gunluk  = Join-Path $Klasor 'gunluk.txt'
$Gorev   = 'SistemReadme'
$Basla   = '<!-- sistem:basla -->'
$Bitir   = '<!-- sistem:bitir -->'

# Donanım adları dışarıdan gelir: Markdown/HTML'i bozmasın diye temizle
function Temizle($s) {
    $t = ("$s" -replace '[\x00-\x1F<>|`\[\]@]', ' ' -replace '\s+', ' ').Trim()
    if ($t.Length -gt 80) { $t = $t.Substring(0, 80) }
    $t
}

# Donanımın bildirdiği üretici kodlarının marka karşılıkları
$UsbMarka = @{ '046D'='Logitech'; '1532'='Razer'; '1038'='SteelSeries'; '1B1C'='Corsair'; '0951'='Kingston/HyperX'
               '03F0'='HP/HyperX'; '0B05'='ASUS'; '045E'='Microsoft'; '413C'='Dell'; '09DA'='A4Tech' }
$KartMarka = @{ '1043'='ASUS'; '1462'='MSI'; '1458'='Gigabyte'; '3842'='EVGA'; '19DA'='Zotac'; '196E'='PNY'
                '1569'='Palit'; '1DA2'='Sapphire'; '148C'='PowerColor'; '1682'='XFX'; '1849'='ASRock'
                '1028'='Dell'; '103C'='HP'; '17AA'='Lenovo' }
$EkranMarka = @{ SAM='Samsung'; GSM='LG'; AUS='ASUS'; ACR='Acer'; AOC='AOC'; BNQ='BenQ'; DEL='Dell'; MSI='MSI'
                 PHL='Philips'; VSC='ViewSonic'; HWP='HP'; LEN='Lenovo'; GBT='Gigabyte'; XMI='Xiaomi' }

function Markali($marka, $ad) {
    if ($marka -and $ad -notlike "*$marka*") { "$marka $ad" } else { $ad }
}

function Harfler($dizi) { -join ($dizi | Where-Object { $_ } | ForEach-Object { [char]$_ }) }

function UsbAdi($id) {
    # Aygıttan yukarı çıkıp USB cihazının kendi bildirdiği adı bul
    for ($i = 0; $i -lt 4 -and $id; $i++) {
        if ($id -like 'USB\*') {
            $ad = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_BusReportedDeviceDesc' -ErrorAction SilentlyContinue).Data
            if ($ad -and $ad -notmatch 'Composite|Input Device|Hub') {
                $marka = if ($id -match 'VID_([0-9A-F]{4})') { $UsbMarka[$Matches[1]] }
                return Markali $marka $ad
            }
        }
        $id = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent' -ErrorAction SilentlyContinue).Data
    }
}

function Aygitlar($sinif) {
    Get-PnpDevice -PresentOnly -Class $sinif -ErrorAction SilentlyContinue |
        ForEach-Object { UsbAdi $_.InstanceId } | Sort-Object -Unique
}

function Tablo {
    $satir = [ordered]@{}
    $os    = Get-CimInstance Win32_OperatingSystem
    $anakart = Get-CimInstance Win32_BaseBoard
    $ram   = @(Get-CimInstance Win32_PhysicalMemory)
    $gb    = [math]::Round(($ram | Measure-Object Capacity -Sum).Sum / 1GB)

    $satir['İşletim sistemi'] = $os.Caption
    $satir['İşlemci']  = (Get-CimInstance Win32_Processor).Name
    $satir['Anakart']  = "$($anakart.Manufacturer) $($anakart.Product)"
    $ramAd = $ram | ForEach-Object { "$($_.Manufacturer) $($_.PartNumber)".Trim() } |
        Where-Object { $_ -notmatch 'Unknown' } | Sort-Object -Unique
    $satir['RAM']      = "$gb GB ($($ram.Count) modül, $($ram[0].ConfiguredClockSpeed) MT/s) $($ramAd -join ', ')"

    # Ekran kartı belleği kayıt defterinden (WMI 4 GB üstünü yanlış gösterir)
    $kayit = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0*'
    $satir['Ekran kartı'] = Get-ItemProperty $kayit -ErrorAction SilentlyContinue |
        Where-Object { $_.'HardwareInformation.qwMemorySize' } |
        ForEach-Object {
            $desc = $_.DriverDesc
            $kart = Get-PnpDevice -PresentOnly -Class Display | Where-Object FriendlyName -eq $desc | Select-Object -First 1
            $marka = if ($kart.InstanceId -match 'SUBSYS_[0-9A-F]{4}([0-9A-F]{4})') { $KartMarka[$Matches[1]] }
            "$(Markali $marka $desc) ($([math]::Round($_.'HardwareInformation.qwMemorySize' / 1GB)) GB)"
        }

    $satir['Depolama'] = Get-PhysicalDisk | Where-Object BusType -ne 'USB' | Sort-Object FriendlyName |
        ForEach-Object { "$($_.FriendlyName) ($([math]::Round($_.Size / 1e9)) GB)" }

    $satir['Monitör'] = Get-CimInstance -Namespace root\wmi WmiMonitorID -ErrorAction SilentlyContinue |
        ForEach-Object {
            $kod = Harfler $_.ManufacturerName
            $marka = if ($EkranMarka[$kod]) { $EkranMarka[$kod] } else { $kod }
            Markali $marka (Harfler $_.UserFriendlyName)
        }

    # Alıcılar ve klavyeler kendini hem klavye hem fare olarak tanıtabiliyor
    $klavye = @(Aygitlar 'Keyboard')
    $fare   = @(Aygitlar 'Mouse')
    if ($klavye -match 'Keyboard') { $klavye = @($klavye -match 'Keyboard') }
    $satir['Klavye'] = $klavye
    $satir['Fare']   = @($fare -notmatch 'Keyboard')
    $satir['Ses']    = Aygitlar 'MEDIA'
    $satir['Kamera'] = Aygitlar 'Camera'

    # Elle yazdıkların otomatik olanların yerine geçer
    if (Test-Path $Cevre) {
        $elle = Get-Content $Cevre -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $elle.PSObject.Properties) { $satir[$p.Name] = $p.Value }
    }

    $md = @($Basla, '| Parça | Model |', '|---|---|')
    foreach ($k in $satir.Keys) {
        $degerler = @($satir[$k] | ForEach-Object { Temizle $_ } | Where-Object { $_ })
        for ($n = 0; $n -lt $degerler.Count; $n++) {
            # Birden fazla parça varsa her biri ayrı satıra: Depolama 1, Depolama 2
            $ad = if ($degerler.Count -gt 1) { "$(Temizle $k) $($n + 1)" } else { Temizle $k }
            $md += "| $ad | $($degerler[$n]) |"
        }
    }
    ($md + $Bitir) -join "`n"
}

function Guncelle {
    $a = Get-Content $Ayar -Raw | ConvertFrom-Json
    $gizli = ConvertTo-SecureString $a.Token
    $token = (New-Object Net.NetworkCredential('', $gizli)).Password
    $url = "https://api.github.com/repos/$($a.Kullanici)/$($a.Kullanici)/contents/README.md"
    $baslik = @{ Authorization = "Bearer $token"; Accept = 'application/vnd.github+json'; 'User-Agent' = 'SistemReadme' }

    $sha = $null; $eski = ''
    try {
        $r = Invoke-RestMethod $url -Headers $baslik
        $sha = $r.sha
        $eski = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($r.content))
    } catch {
        if ($_.Exception.Response.StatusCode.value__ -ne 404) { throw }
    }

    $blok = Tablo
    $i = $eski.IndexOf($Basla); $j = $eski.IndexOf($Bitir)
    if ($i -ge 0 -and $j -gt $i) {
        $yeni = $eski.Substring(0, $i) + $blok + $eski.Substring($j + $Bitir.Length)
    } elseif ($i -lt 0 -and $j -lt 0) {
        $yeni = ($eski.TrimEnd() + "`n`n" + $blok + "`n").TrimStart()
    } else {
        throw "README'deki işaretler bozuk, dosyaya dokunulmadı."
    }

    if (($yeni -replace "`r") -ceq ($eski -replace "`r")) { return 'Değişiklik yok.' }

    $govde = @{ message = 'Sistem bilgisi güncellendi'
                content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($yeni)) }
    if ($sha) { $govde.sha = $sha }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($govde | ConvertTo-Json))
    Invoke-RestMethod $url -Method Put -Headers $baslik -Body $bytes -ContentType 'application/json' | Out-Null
    'README güncellendi.'
}

if ($Onizle) { Tablo; return }

if ($Kaldir) {
    Unregister-ScheduledTask -TaskName $Gorev -Confirm:$false -ErrorAction SilentlyContinue
    if (Test-Path $Klasor) { Remove-Item $Klasor -Recurse -Force }
    'Kaldırıldı. GitHub''daki token''ı da silmeyi unutma.'
    return
}

if ($Kur) {
    New-Item $Klasor -ItemType Directory -Force | Out-Null
    $kullanici = Read-Host 'GitHub kullanıcı adın'
    if ($kullanici -notmatch '^[A-Za-z0-9-]{1,39}$') { throw 'Geçersiz kullanıcı adı.' }
    $token = Read-Host 'Token (ekranda görünmez)' -AsSecureString
    # DPAPI ile şifrelenir: yalnızca bu Windows hesabı bu bilgisayarda açabilir
    @{ Kullanici = $kullanici; Token = ConvertFrom-SecureString $token } |
        ConvertTo-Json | Set-Content $Ayar
    $kopya = Join-Path $Klasor 'sistem.ps1'
    if ($PSCommandPath -ne $kopya) { Copy-Item $PSCommandPath $kopya -Force }

    Guncelle

    $hedef = Join-Path $Klasor 'sistem.ps1'
    $ben = "$env:USERDOMAIN\$env:USERNAME"
    $eylem = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$hedef`""
    $tetik = New-ScheduledTaskTrigger -AtLogOn -User $ben
    $tetik.Delay = 'PT1M'
    $kimlik = New-ScheduledTaskPrincipal -UserId $ben -LogonType Interactive -RunLevel Limited
    $secenek = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $Gorev -Action $eylem -Trigger $tetik -Principal $kimlik -Settings $secenek -Force | Out-Null
    'Kurulum tamam. Her oturum açılışında çalışacak.'
    return
}

# Açılışta çalışan kısım: internet yoksa birkaç kez dene
foreach ($deneme in 1..5) {
    try {
        "$(Get-Date -Format s) $(Guncelle)" | Set-Content $Gunluk
        break
    } catch {
        "$(Get-Date -Format s) HATA: $($_.Exception.Message)" | Set-Content $Gunluk
        Start-Sleep -Seconds 60
    }
}
