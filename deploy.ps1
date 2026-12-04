param (
    [Parameter(Mandatory=$true)]
    [string]$TenantId,

    [Parameter(Mandatory=$true)]
    [string]$ClientId,

    [Parameter(Mandatory=$true)]
    [string]$ClientSecret,

    [Parameter(Mandatory=$true)]
    [string]$WorkspaceId
)

$ErrorActionPreference = "Stop"

Write-Host "========================================="
Write-Host "PBIP Deployment to Microsoft Fabric"
Write-Host "========================================="

# -------------------------------------------------------
# Validate Workspace ID
# -------------------------------------------------------

if ([string]::IsNullOrWhiteSpace($WorkspaceId)) {
    throw "WorkspaceId cannot be empty."
}

Write-Host "Target Workspace ID: $WorkspaceId"


# -------------------------------------------------------
# Create module directory
# -------------------------------------------------------

$moduleFolder = Join-Path $PSScriptRoot "modules"

New-Item `
    -ItemType Directory `
    -Path $moduleFolder `
    -Force | Out-Null


# -------------------------------------------------------
# Download FabricPS-PBIP module
# -------------------------------------------------------

$baseUrl = "https://raw.githubusercontent.com/microsoft/Analysis-Services/master/pbidevmode/fabricps-pbip"

$moduleFiles = @(
    "FabricPS-PBIP.psm1",
    "FabricPS-PBIP.psd1"
)

foreach ($file in $moduleFiles) {

    $url = "$baseUrl/$file"
    $destination = Join-Path $moduleFolder $file

    Write-Host "Downloading $file..."

    Invoke-WebRequest `
        -Uri $url `
        -OutFile $destination
}


# -------------------------------------------------------
# Import Fabric module
# -------------------------------------------------------

Import-Module `
    "$moduleFolder\FabricPS-PBIP.psd1" `
    -Force

Write-Host "Fabric PBIP module loaded."


# -------------------------------------------------------
# Prepare Service Principal credential
# -------------------------------------------------------

$secureSecret = ConvertTo-SecureString `
    $ClientSecret `
    -AsPlainText `
    -Force

$credential = New-Object `
    System.Management.Automation.PSCredential(
        $ClientId,
        $secureSecret
    )


# -------------------------------------------------------
# Authenticate Service Principal
# -------------------------------------------------------

Write-Host "Authenticating service principal..."

Connect-AzAccount `
    -ServicePrincipal `
    -Tenant $TenantId `
    -Credential $credential `
    -WarningAction SilentlyContinue | Out-Null

Write-Host "Service principal authenticated."


# -------------------------------------------------------
# Initialize Fabric Authentication
# -------------------------------------------------------

Set-FabricAuthToken

Write-Host "Connected to Microsoft Fabric."


# -------------------------------------------------------
# Verify target workspace
# -------------------------------------------------------

Write-Host "Verifying target workspace..."

$workspace = Invoke-FabricAPIRequest `
    -Uri "workspaces/$WorkspaceId" `
    -Method GET

if (-not $workspace) {
    throw "Workspace ID '$WorkspaceId' could not be accessed."
}

Write-Host "Workspace found:"
Write-Host "Name: $($workspace.displayName)"
Write-Host "ID:   $($workspace.id)"


# -------------------------------------------------------
# Set PBIP project paths
# -------------------------------------------------------

$semanticModelPath = Join-Path `
    $PSScriptRoot `
    "Newtest file.SemanticModel"

$reportPath = Join-Path `
    $PSScriptRoot `
    "Newtest file.Report"


# -------------------------------------------------------
# Verify Semantic Model folder
# -------------------------------------------------------

if (-not (Test-Path -LiteralPath $semanticModelPath)) {

    throw "Semantic Model folder was not found: $semanticModelPath"
}


# -------------------------------------------------------
# Verify Report folder
# -------------------------------------------------------

if (-not (Test-Path -LiteralPath $reportPath)) {

    throw "Report folder was not found: $reportPath"
}


# -------------------------------------------------------
# Deploy Semantic Model
# -------------------------------------------------------

Write-Host ""
Write-Host "========================================="
Write-Host "Deploying Semantic Model:"
Write-Host "Newtest file.SemanticModel"
Write-Host "========================================="

$semanticModelResult = Import-FabricItem `
    -workspaceId $WorkspaceId `
    -path $semanticModelPath


# -------------------------------------------------------
# Validate Semantic Model deployment
# -------------------------------------------------------

if (-not $semanticModelResult) {

    throw "Semantic Model deployment did not return an item."
}

$semanticModelId = $semanticModelResult.id

if ([string]::IsNullOrWhiteSpace($semanticModelId)) {

    throw "Unable to determine deployed Semantic Model ID."
}

Write-Host ""
Write-Host "Semantic Model deployment successful."
Write-Host "Semantic Model ID: $semanticModelId"


# -------------------------------------------------------
# Configure Report Semantic Model binding
# -------------------------------------------------------

$reportProperties = @{
    semanticModelId = $semanticModelId
}


# -------------------------------------------------------
# Deploy Report
# -------------------------------------------------------

Write-Host ""
Write-Host "========================================="
Write-Host "Deploying Report:"
Write-Host "Newtest file.Report"
Write-Host "========================================="

$reportResult = Import-FabricItem `
    -workspaceId $WorkspaceId `
    -path $reportPath `
    -itemProperties $reportProperties


# -------------------------------------------------------
# Validate Report deployment
# -------------------------------------------------------

if (-not $reportResult) {

    throw "Report deployment did not return an item."
}

$reportId = $reportResult.id

if ([string]::IsNullOrWhiteSpace($reportId)) {

    throw "Unable to determine deployed Report ID."
}

Write-Host ""
Write-Host "Report deployment successful."
Write-Host "Report ID: $reportId"


# -------------------------------------------------------
# Deploymentent Summary
# -------------------------------------------------------

Write-Host ""
Write-Host "========================================="
Write-Host "PBIP deployment completed successfully."
Write-Host "========================================="
Write-Host "Workspace:"
Write-Host $workspace.displayName

Write-Host ""
Write-Host "Semantic Model:"
Write-Host "Name: Newtest file"
Write-Host "ID:   $semanticModelId"

Write-Host ""
Write-Host "Report:"
Write-Host "Name: Newtest file"
Write-Host "ID:   $reportId"

Write-Host "========================================="
