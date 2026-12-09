# Edition catalog and local inventory preview. No paid entitlements are issued here.
function Get-NDEditions{
    $data=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Editions.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if($data.schemaVersion -ne 1 -or @($data.editions).Count -ne 3){throw 'Edition catalog is invalid.'}
    $data.editions
}
function Export-NDBusinessInventory{
    $dlg=New-Object Windows.Forms.SaveFileDialog
    $dlg.Filter='CSV inventory (*.csv)|*.csv';$dlg.DefaultExt='csv';$dlg.AddExtension=$true;$dlg.FileName='NodeDistro-PC-Inventory.csv'
    try{
        if($dlg.ShowDialog($form) -ne 'OK'){return}
        $rows=New-Object 'System.Collections.Generic.List[object]'
        function Add-InventoryRow([string]$category,[string]$item,[string]$value){
            $safe=@($category,$item,$value)|ForEach-Object {if($_ -match '^[\s]*[=+\-@]' -or $_ -match '^[\t\r\n]'){"'"+$_}else{$_}}
            $rows.Add([pscustomobject]@{Category=$safe[0];Item=$safe[1];Value=$safe[2]})
        }
        $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        Add-InventoryRow 'OS' 'Caption' $os.Caption
        Add-InventoryRow 'OS' 'Build' $os.BuildNumber
        foreach($cpu in @(Get-CimInstance Win32_Processor -ErrorAction Stop)){Add-InventoryRow 'CPU' 'Model' $cpu.Name;Add-InventoryRow 'CPU' 'Logical processors' ([string]$cpu.NumberOfLogicalProcessors)}
        foreach($gpu in @(Get-CimInstance Win32_VideoController -ErrorAction Stop)){Add-InventoryRow 'Graphics' 'Adapter' $gpu.Name;Add-InventoryRow 'Graphics' 'Driver' $gpu.DriverVersion}
        foreach($d in @(Get-Disk -ErrorAction Stop)){Add-InventoryRow 'Storage' ("Disk "+$d.Number) ("$($d.FriendlyName) | $([math]::Round($d.Size/1GB,2)) GiB | $($d.HealthStatus)")}
        $rows|Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
        $status.Text='Local inventory CSV saved. Review before sharing.'
    }catch{Show-Error $_.Exception.Message}finally{$dlg.Dispose()}
}
function Show-NDEditions{
    Clear-Tools;$title.Text='NodeDistro editions'
    try{
        $lines=@('FREE / PREMIUM / BUSINESS','All current tools are available in the preview. Paid licensing and prices are not active.','')
        foreach($e in @(Get-NDEditions)){
            $lines+=("$($e.name) | $($e.price) | $($e.audience)","$($e.availability)")
            foreach($f in $e.features){$lines+=('  - '+$f)}
            $lines+=''
        }
        $out.Text=$lines -join [Environment]::NewLine
        Tool-Button 'Compare editions' {Open-Official 'https://nodedistro.github.io/NodeDistro-PC-Diagnostics/#editions'}
        Tool-Button 'Export inventory CSV' {Export-NDBusinessInventory}
    }catch{Show-Error $_.Exception.Message}
}
Nav-Button 'Free / Premium / Business' {Show-NDEditions}
