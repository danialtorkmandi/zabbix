
$ZabbixServerIP = "Zabbix-Server-IP"  
$DownloadUrl = "https://cdn.zabbix.com/zabbix/binaries/stable/7.4/7.4.5/zabbix_agent2-7.4.5-windows-amd64-openssl.msi" 
$LocalDownloadPath = "$env:TEMP\zabbix_agent.msi"
$ZabbixInstallDir = "C:\Program Files\Zabbix Agent 2" # Check path based on which agent you use
$ZabbixConfFile = "C:\Program Files\Zabbix Agent 2\zabbix_agent2.conf"
$ServiceName = "Zabbix Agent 2" 
$Hostname = $env:COMPUTERNAME

# --- 2. Download the MSI ---
Write-Host "Downloading Zabbix Agent MSI from $DownloadUrl..."
try {
    # Use Invoke-WebRequest to download the file
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $LocalDownloadPath
    Write-Host "Download successful."
} catch {
    Write-Error "Failed to download Zabbix MSI. $($_.Exception.Message)"
    exit 1
}

# --- 3. Run the MSI Installation ---
Write-Host "Starting Zabbix MSI installation..."
$MsiArgs = "/i `"$LocalDownloadPath`" SERVER=`"$ZabbixServerIP`" SERVERACTIVE=`"$ZabbixServerIP`" /qn"

try {
    # Use Start-Process for the MSI installer
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $MsiArgs -Wait -PassThru
    
    if ($process.ExitCode -ne 0) {
        Write-Error "MSI installation failed with exit code $($process.ExitCode)."
        exit 2
    }
    Write-Host "Installation successful."
} catch {
    Write-Error "Failed to execute MSI installer. $($_.Exception.Message)"
    exit 3
}

# --- 4. Dynamic Configuration Update (Hostname) ---
Write-Host "Updating configuration file to set Hostname=$Hostname..."
try {
    if (-not (Test-Path $ZabbixConfFile)) {
        throw "Zabbix configuration file not found at $ZabbixConfFile."
    }
    
    # Read, replace Hostname line, and write back
    (Get-Content $ZabbixConfFile) | 
        ForEach-Object { 
            if ($_ -match "^Hostname=") {
                "Hostname=$Hostname"
            } else {
                $_
            }
        } | 
        Set-Content $ZabbixConfFile -Force

    Write-Host "Hostname updated successfully."
} catch {
    Write-Error "Configuration update failed. $($_.Exception.Message)"
    exit 4
}
--
Write-Host "Attempting to stop $ServiceName service via SC.exe..."

try {
    # 5a. Use Stop-Service with a Service Object (More robust than by name string)
    Get-Service -Name $ServiceName -ErrorAction Stop | Stop-Service -Force -ErrorAction Stop
    Write-Host "$ServiceName stopped successfully."

    # 5b. Wait a moment for the service to release its resources
    Start-Sleep -Seconds 5 

    # 5c. Use Start-Service to bring it back up
    Start-Service -Name $ServiceName -ErrorAction Stop
    
    Write-Host "Zabbix Agent deployment completed successfully! Service is running."
    exit 0
} catch {
    Write-Error "Failed to control the $ServiceName service. Details: $($_.Exception.Message)"
    
    # As a fallback, try the direct sc.exe command if the cmdlet fails
    Write-Host "Attempting final restart via SC.exe commands..."
    & cmd /c "sc stop ""$ServiceName"""
    Start-Sleep -Seconds 3 
    & cmd /c "sc start ""$ServiceName"""

    # If the fallback fails, log the error but don't stop the whole process
    if (-not (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue).Status -eq 'Running') {
        Write-Error "Service could not be verified as running. Manual check required."
        exit 5
    }
    
    exit 0 # Exit successfully if the configuration was applied, even if restart was difficult.
}
