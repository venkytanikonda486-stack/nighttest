param (
    [Parameter(Mandatory = $true)]
    [string]$TenantId,

    [Parameter(Mandatory = $true)]
    [string]$ClientId,

    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,

    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId
)

$ErrorActionPreference = "Stop"

Write-Host "========================================="
Write-Host "PBIP Deployment to Microsoft Fabric"
Write-Host "========================================="

# =======================================================
# Validate parameters
# =======================================================

if ([string]::IsNullOrWhiteSpace($TenantId)) {
    throw "TenantId cannot be empty."
}

if ([string]::IsNullOrWhiteSpace($ClientId)) {
    throw "ClientId cannot be empty."
}

if ([string]::IsNullOrWhiteSpace($ClientSecret)) {
    throw "ClientSecret cannot be empty."
}

if ([string]::IsNullOrWhiteSpace($WorkspaceId)) {
    throw "WorkspaceId cannot be empty."
}

Write-Host "Target Workspace ID: $WorkspaceId"


# =======================================================
# Create module directory
# =======================================================

$moduleFolder = Join-Path $PSScriptRoot "modules"

New-Item `
    -ItemType Directory `
    -Path $moduleFolder `
    -Force | Out-Null


# =======================================================
# Download Microsoft Fabric PBIP PowerShell module
# =======================================================

$baseUrl = "https://raw.githubusercontent.com/microsoft/Analysis-Services/master/pbidevmode/fabricps-pbip"

$moduleFiles = @(
    "FabricPS-PBIP.psm1",
    "FabricPS-PBIP.psd1"
)

foreach ($file in $moduleFiles) {

    Write-Host "Downloading $file..."

    $downloadUrl = "$baseUrl/$file"
    $destination = Join-Path $moduleFolder $file

    Invoke-WebRequest `
        -Uri $downloadUrl `
        -OutFile $destination
}


# =======================================================
# Import Fabric module
# =======================================================

Import-Module `
    "$moduleFolder\FabricPS-PBIP.psd1" `
    -Force

Write-Host "Fabric PBIP module loaded."

# Confirm required Fabric functions loaded

if (-not (Get-Command Import-FabricItem -ErrorAction SilentlyContinue)) {
    throw "Import-FabricItem was not loaded from the FabricPS-PBIP module."
}

if (-not (Get-Command Invoke-FabricAPIRequest -ErrorAction SilentlyContinue)) {
    throw "Invoke-FabricAPIRequest was not loaded from the FabricPS-PBIP module."
}

if (-not (Get-Command Set-FabricAuthToken -ErrorAction SilentlyContinue)) {
    throw "Set-FabricAuthToken was not loaded from the FabricPS-PBIP module."
}

Write-Host "Fabric deployment functions are available."


# =======================================================
# Create Service Principal credential
# =======================================================

$secureSecret = ConvertTo-SecureString `
    $ClientSecret `
    -AsPlainText `
    -Force

$credential = New-Object `
    System.Management.Automation.PSCredential(
        $ClientId,
        $secureSecret
    )


# =======================================================
# Authenticate Service Principal
# =======================================================

Write-Host "Authenticating service principal..."

Connect-AzAccount `
    -ServicePrincipal `
    -Tenant $TenantId `
    -Credential $credential `
    -WarningAction SilentlyContinue | Out-Null

Write-Host "Service principal authenticated."


# =======================================================
# Initialize Fabric authentication
# =======================================================

Set-FabricAuthToken

Write-Host "Connected to Microsoft Fabric."


# =======================================================
# Verify target workspace
# =======================================================

Write-Host "Verifying target workspace..."

$workspace = Invoke-FabricAPIRequest `
    -Uri "workspaces/$WorkspaceId" `
    -Method GET

if (-not $workspace) {
    throw "Workspace '$WorkspaceId' could not be accessed."
}

Write-Host ""
Write-Host "Workspace found:"
Write-Host "Name: $($workspace.displayName)"
Write-Host "ID:   $($workspace.id)"


# =======================================================
# Discover all Semantic Models
# =======================================================

Write-Host ""
Write-Host "========================================="
Write-Host "Discovering PBIP projects"
Write-Host "========================================="

$semanticModels = @(
    Get-ChildItem `
        -Path $PSScriptRoot `
        -Directory `
        -Filter "*.SemanticModel"
)

if ($semanticModels.Count -eq 0) {
    throw "No .SemanticModel folders were found in the repository."
}

Write-Host "Semantic Models found: $($semanticModels.Count)"

foreach ($model in $semanticModels) {
    Write-Host " - $($model.Name)"
}


# =======================================================
# Deployment tracking
# =======================================================

$deployedProjects = @()
$failedProjects = @()
$skippedReports = @()


# =======================================================
# Deploy all PBIP projects
# =======================================================

foreach ($semanticModel in $semanticModels) {

    # Remove ".SemanticModel" from folder name
    $projectName = $semanticModel.Name -replace '\.SemanticModel$', ''

    $semanticModelPath = $semanticModel.FullName

    $reportFolderName = "$projectName.Report"

    $reportPath = Join-Path `
        $PSScriptRoot `
        $reportFolderName

    Write-Host ""
    Write-Host "========================================="
    Write-Host "Processing PBIP project:"
    Write-Host $projectName
    Write-Host "========================================="


    try {

        # =================================================
        # Validate Semantic Model
        # =================================================

        $pbismFile = Get-ChildItem `
            -LiteralPath $semanticModelPath `
            -Filter "*.pbism" `
            -File `
            -ErrorAction SilentlyContinue |
            Select-Object -First 1

        if (-not $pbismFile) {
            throw "No .pbism definition was found in '$($semanticModel.Name)'."
        }


        # =================================================
        # Deploy Semantic Model
        # =================================================

        Write-Host ""
        Write-Host "Deploying Semantic Model:"
        Write-Host $semanticModel.Name

        $semanticModelResult = Import-FabricItem `
            -workspaceId $WorkspaceId `
            -path $semanticModelPath


        if (-not $semanticModelResult) {
            throw "Semantic Model deployment did not return an item."
        }


        $semanticModelId = $semanticModelResult.id


        if ([string]::IsNullOrWhiteSpace($semanticModelId)) {
            throw "Unable to determine Semantic Model ID for '$projectName'."
        }


        Write-Host ""
        Write-Host "Semantic Model deployment successful."
        Write-Host "Semantic Model ID: $semanticModelId"


        # =================================================
        # Check for matching Report
        # =================================================

        if (-not (Test-Path -LiteralPath $reportPath)) {

            Write-Warning "Matching report folder was not found:"
            Write-Warning $reportFolderName

            Write-Warning "Semantic Model was deployed without a Report."

            $skippedReports += $projectName

            $deployedProjects += [PSCustomObject]@{
                ProjectName     = $projectName
                SemanticModelId = $semanticModelId
                ReportId        = ""
                Status          = "Semantic Model only"
            }

            continue
        }


        # =================================================
        # Validate Report
        # =================================================

        $pbirFile = Get-ChildItem `
            -LiteralPath $reportPath `
            -Filter "*.pbir" `
            -File `
            -ErrorAction SilentlyContinue |
            Select-Object -First 1

        if (-not $pbirFile) {
            throw "No .pbir definition was found in '$reportFolderName'."
        }


        # =================================================
        # Prepare Report binding
        # =================================================

        $reportProperties = @{
            semanticModelId = $semanticModelId
        }


        # =================================================
        # Deploy Report
        # =================================================

        Write-Host ""
        Write-Host "Deploying Report:"
        Write-Host $reportFolderName

        Write-Host "Binding Report to Semantic Model:"
        Write-Host $semanticModelId


        $reportResult = Import-FabricItem `
            -workspaceId $WorkspaceId `
            -path $reportPath `
            -itemProperties $reportProperties


        if (-not $reportResult) {
            throw "Report deployment did not return an item."
        }


        $reportId = $reportResult.id


        if ([string]::IsNullOrWhiteSpace($reportId)) {
            throw "Unable to determine Report ID for '$projectName'."
        }


        Write-Host ""
        Write-Host "Report deployment successful."
        Write-Host "Report ID: $reportId"


        # =================================================
        # Record successful deployment
        # =================================================

        $deployedProjects += [PSCustomObject]@{
            ProjectName     = $projectName
            SemanticModelId = $semanticModelId
            ReportId        = $reportId
            Status          = "Semantic Model + Report"
        }


        Write-Host ""
        Write-Host "Project deployment completed:"
        Write-Host $projectName

    }
    catch {

        Write-Error "Deployment failed for project '$projectName'."

        Write-Error $_

        $failedProjects += [PSCustomObject]@{
            ProjectName = $projectName
            Error       = $_.Exception.Message
        }

        throw
    }
}


# =======================================================
# Deployment Summary
# =======================================================

Write-Host ""
Write-Host "========================================="
Write-Host "PBIP DEPLOYMENT SUMMARY"
Write-Host "========================================="

Write-Host "Workspace:"
Write-Host $workspace.displayName

Write-Host ""

foreach ($project in $deployedProjects) {

    Write-Host "-----------------------------------------"
    Write-Host "Project: $($project.ProjectName)"
    Write-Host "Status:  $($project.Status)"
    Write-Host "Semantic Model ID: $($project.SemanticModelId)"

    if (-not [string]::IsNullOrWhiteSpace($project.ReportId)) {
        Write-Host "Report ID:         $($project.ReportId)"
    }
}

if ($skippedReports.Count -gt 0) {

    Write-Host ""
    Write-Host "Projects without matching Reports:"

    foreach ($project in $skippedReports) {
        Write-Host " - $project"
    }
}


Write-Host ""
Write-Host "========================================="
Write-Host "ALL PBIP PROJECTS DEPLOYED SUCCESSFULLY"
Write-Host "========================================="
