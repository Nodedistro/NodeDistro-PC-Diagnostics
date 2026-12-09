# Native image tools are limited to new ordinary image files.
function Initialize-NDImageEngine{
    if(-not ('NDImageEngine' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'ImageEngine.cs') -ErrorAction Stop}
}
function Select-NDImage{
    $d=New-Object Windows.Forms.OpenFileDialog;$d.Filter='Raw disk images (*.img;*.raw;*.dd)|*.img;*.raw;*.dd';$d.CheckFileExists=$true
    try{if($d.ShowDialog($form) -eq 'OK'){return $d.FileName}}finally{$d.Dispose()}
}
function Invoke-NDImageAction([string]$operation){
    try{
        $src=Select-NDImage;if(-not $src){return}
        Initialize-NDImageEngine
        if($operation -eq 'Inspect'){Standard-Tools;Show-Section 'Validated GPT image inspection' {[NDImageEngine]::Inspect($src)};Tool-Button 'Back' {Show-NDImageTools};return}
        $dlg=New-Object Windows.Forms.SaveFileDialog;$dlg.Filter='Raw image (*.img)|*.img';$dlg.DefaultExt='img';$dlg.AddExtension=$true;$dlg.OverwritePrompt=$true
        try{if($dlg.ShowDialog($form) -ne 'OK'){return};$dest=$dlg.FileName}finally{$dlg.Dispose()}
        if(-not (Confirm-Action "Create a NEW image at $dest? The source is read-only. Up to 64 GiB is supported. This operation can take time and block the window. An incomplete output must not be used.")){return}
        Standard-Tools;Show-Section 'Image operation result' {if($operation -eq 'Clone'){[NDImageEngine]::Clone($src,$dest)}else{[NDImageEngine]::Recover($src,$dest)}}
        Tool-Button 'Back' {Show-NDImageTools}
    }catch{Show-Error $_.Exception.Message}
}
function Show-NDImageTools{
    Clear-Tools;$title.Text='Native image tools'
    $out.Text=@'
Clone: byte-for-byte file image copy with full SHA-256 verification.
Inspect: validate GPT primary and backup headers, CRCs and entry bounds.
Repair copy: reconstruct one invalid GPT table from the valid other copy.

Only ordinary local raw image files up to 64 GiB, 512-byte GPT sectors for GPT tools.
Never writes to source images, physical disks or existing destination files.
This is not live physical disk cloning or deleted-entry carving.
Do not attach a cloned image alongside its original without resolving duplicate disk IDs.
Incomplete output after an error must not be used.
'@
    Tool-Button 'Clone image' {Invoke-NDImageAction 'Clone'}
    Tool-Button 'Inspect GPT' {Invoke-NDImageAction 'Inspect'}
    Tool-Button 'Repair GPT copy' {Invoke-NDImageAction 'Recover'}
}
Nav-Button 'Native image tools' {Show-NDImageTools}
