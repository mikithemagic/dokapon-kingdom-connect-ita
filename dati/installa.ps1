# Traduzione italiana di Dokapon Kingdom: Connect (Steam)
#   installa.ps1                      installa l'italiano (tiene una copia dei file originali)
#   installa.ps1 -Ripristina          rimette i file originali
#   installa.ps1 -Cartella "D:\..."   usa la cartella indicata invece di cercarla
# Codici di uscita: 0 riuscito, 1 non riuscito (nessun file del gioco modificato)
param([switch]$Ripristina, [string]$Cartella)
$ErrorActionPreference = 'Stop'

$appid = '2338140'
$nome = 'Dokapon Kingdom Connect'
$file = @(
    @{ dove = 'assets\Data_eng.cpk'; patch = 'Data_eng.dkp' }
    @{ dove = 'DkkStm.exe'; patch = 'DkkStm.dkp' }
)

function Get-Impronta([string]$f) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash }

function Find-Gioco {
    $basi = @()
    foreach ($k in @('HKCU:\Software\Valve\Steam|SteamPath', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam|InstallPath', 'HKLM:\SOFTWARE\Valve\Steam|InstallPath')) {
        $c, $v = $k.Split('|')
        try { $basi += (Get-ItemProperty -Path $c -Name $v).$v } catch { }
    }
    $librerie = @($basi)
    foreach ($b in $basi) {
        $vdf = Join-Path $b 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"')) { $librerie += $m.Groups[1].Value.Replace('\\', '\') }
        }
    }
    foreach ($l in $librerie) {
        $dir = $nome
        $acf = "$l\steamapps\appmanifest_$appid.acf"
        if (Test-Path -LiteralPath $acf) {
            $m = [regex]::Match([IO.File]::ReadAllText($acf), '"installdir"\s+"([^"]+)"')
            if ($m.Success) { $dir = $m.Groups[1].Value }
        }
        $g = "$l\steamapps\common\$dir"
        if (Test-Path -LiteralPath "$g\DkkStm.exe") { return (Resolve-Path -LiteralPath $g).ProviderPath }
    }
}

# --- formato delle patch: gzip; 'DKP1', sha256 originale, sha256 italiano, lunghezza (u64), operazioni (u32),
#     poi per ogni operazione: posizione, byte da copiare, byte nuovi (u32); in fondo tutti i byte nuovi
function Read-Patch([string]$f) {
    $i = [IO.File]::OpenRead($f); $o = New-Object IO.MemoryStream
    try { $g = New-Object IO.Compression.GZipStream($i, [IO.Compression.CompressionMode]::Decompress); $g.CopyTo($o) } finally { $i.Dispose() }
    $z = $o.ToArray()
    if ([Text.Encoding]::ASCII.GetString($z, 0, 4) -ne 'DKP1') { throw "Patch non valida: $f" }
    @{ z = $z
       orig = [BitConverter]::ToString($z, 4, 32).Replace('-', '')
       ita = [BitConverter]::ToString($z, 36, 32).Replace('-', '')
       lung = [BitConverter]::ToUInt64($z, 68); n = [BitConverter]::ToUInt32($z, 76) }
}

function Write-Italiano($p, [string]$da, [string]$a) {
    $x = [IO.File]::ReadAllBytes($da); $z = $p.z
    $out = [IO.File]::Create($a)
    try {
        $q = 80; $d = 80 + 12 * $p.n
        for ($i = 0; $i -lt $p.n; $i++) {
            $pos = [BitConverter]::ToUInt32($z, $q); $c = [BitConverter]::ToUInt32($z, $q + 4); $k = [BitConverter]::ToUInt32($z, $q + 8); $q += 12
            if ($c) { $out.Write($x, $pos, $c) }
            if ($k) { $out.Write($z, $d, $k); $d += $k }
        }
    } finally { $out.Dispose() }
    if ((Get-Impronta $a) -ne $p.ita) { throw 'Il file tradotto non risulta corretto.' }
}

$temp = @(); $fatti = @()
try {
    if ($Cartella) { $gioco = $Cartella.Trim('"').TrimEnd('\') } else { $gioco = Find-Gioco }
    while (-not $gioco -or -not (Test-Path -LiteralPath "$gioco\DkkStm.exe")) {
        if ($Cartella) { throw "In questa cartella non c'e' il gioco: $gioco" }
        Write-Host 'Non trovo il gioco. In Steam: tasto destro sul gioco > Gestisci > Sfoglia i file locali.'
        $gioco = (Read-Host 'Incolla qui il percorso della cartella (Invio per uscire)').Trim('"').TrimEnd('\')
        if (-not $gioco) { throw 'Nessuna cartella indicata.' }
    }
    Write-Host "Gioco: $gioco"
    foreach ($g in @(Get-Process DkkStm -ErrorAction SilentlyContinue)) { throw 'Il gioco e'' aperto: chiudilo e riprova.' }

    $copie = "$gioco\_originali_prima_della_traduzione"
    $elenco = "$copie\versioni_installate.txt"
    $noti = @(); if (Test-Path -LiteralPath $elenco) { $noti = @(Get-Content -LiteralPath $elenco) }

    # 1) tutti i controlli, prima di toccare qualcosa
    foreach ($f in $file) {
        $f.p = Read-Patch (Join-Path $PSScriptRoot $f.patch)
        $f.qui = Join-Path $gioco $f.dove
        $f.copia = Join-Path $copie (Split-Path $f.dove -Leaf)
        if (-not (Test-Path -LiteralPath $f.qui)) { throw "Manca un file del gioco: $($f.qui)" }
        $f.ora = Get-Impronta $f.qui
        $f.buona = (Test-Path -LiteralPath $f.copia) -and ((Get-Impronta $f.copia) -eq $f.p.orig)
        if ($f.ora -ne $f.p.orig) {
            if ($f.ora -ne $f.p.ita -and $noti -notcontains $f.ora) {
                throw "$($f.dove) non e' la versione prevista (gioco aggiornato, o un'altra mod).`n  Se hai altre mod, in Steam usa Proprieta' > File installati > Verifica integrita', poi riprova."
            }
            if (-not $f.buona -and ($Ripristina -or $f.ora -ne $f.p.ita)) {
                throw "Manca la copia originale di $($f.dove).`n  In Steam usa Proprieta' > File installati > Verifica integrita': rimette i file originali."
            }
        }
        $f.meta = if ($Ripristina) { $f.p.orig } else { $f.p.ita }
    }
    if (-not @($file | Where-Object { $_.ora -ne $_.meta })) {
        if ($Ripristina) { Write-Host 'I file sono gia'' quelli originali.' } else { Write-Host 'La traduzione e'' gia'' installata.' }
        exit 0
    }

    # 2) copia degli originali, poi i file nuovi accanto a quelli del gioco
    if (-not $Ripristina) { [void](New-Item -ItemType Directory -Force -Path $copie) }
    foreach ($f in $file) {
        if ($f.ora -eq $f.meta) { continue }
        if (-not $Ripristina -and -not $f.buona) {
            Copy-Item -LiteralPath $f.qui -Destination $f.copia -Force
            if ((Get-Impronta $f.copia) -ne $f.p.orig) { throw "Copia di sicurezza non riuscita: $($f.copia)" }
        }
        $f.nuovo = "$($f.qui).nuovo"; $temp += $f.nuovo
        Write-Host "Preparo $($f.dove)..."
        if ($Ripristina) { Copy-Item -LiteralPath $f.copia -Destination $f.nuovo -Force } else { Write-Italiano $f.p $f.copia $f.nuovo }
        if ((Get-Impronta $f.nuovo) -ne $f.meta) { throw "File preparato non corretto: $($f.dove)" }
    }

    # 3) scambio: se qualcosa va storto si torna com'era
    if (-not $Ripristina) { Add-Content -LiteralPath $elenco -Value @($file | ForEach-Object { $_.p.ita }) -Encoding Ascii }
    foreach ($f in $file) {
        if ($f.ora -eq $f.meta) { continue }
        $f.vecchio = "$($f.qui).vecchio"
        if (Test-Path -LiteralPath $f.vecchio) { Remove-Item -LiteralPath $f.vecchio -Force }
        Move-Item -LiteralPath $f.qui -Destination $f.vecchio
        $fatti += $f
        Move-Item -LiteralPath $f.nuovo -Destination $f.qui
    }
    foreach ($f in $fatti) { Remove-Item -LiteralPath $f.vecchio -Force }
    $fatti = @()
    if ($Ripristina) { Write-Host 'Fatto: file originali ripristinati.' } else { Write-Host 'Fatto: traduzione italiana installata. Buon divertimento!' }
    exit 0
} catch {
    foreach ($f in $fatti) {
        if (Test-Path -LiteralPath $f.vecchio) {
            if (Test-Path -LiteralPath $f.qui) { Remove-Item -LiteralPath $f.qui -Force }
            Move-Item -LiteralPath $f.vecchio -Destination $f.qui
        }
    }
    Write-Host ''
    if ($_.Exception -is [UnauthorizedAccessException] -or $_.Exception.InnerException -is [UnauthorizedAccessException]) {
        Write-Host 'Windows non permette di scrivere nella cartella del gioco: tasto destro sul file .bat > Esegui come amministratore.'
    } else { Write-Host "NON RIUSCITO: $($_.Exception.Message)" }
    Write-Host 'I file del gioco sono rimasti come prima.'
    exit 1
} finally {
    foreach ($t in $temp) { if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Force } }
}
