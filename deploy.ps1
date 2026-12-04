# =======================================================
# Discover all Semantic Models
# =======================================================

Write-Host ""
Write-Host "========================================="
Write-Host "Discovering PBIP projects"
Write-Host "========================================="

$semanticModels = Get-ChildItem `
    -Path $PSScriptRoot `
    -Directory `
    -Filter "*.SemanticModel"

if (-not $semanticModels) {
    throw "No .SemanticModel folders were found."
}

Write-Host "Semantic Models found: $($semanticModels.Count)"

foreach ($model in $semanticModels) {
    Write-Host " - $($model.Name)"
}


# =======================================================
# Deploy each Semantic Model and its matching Report
# =======================================================

foreach ($semanticModel in $semanticModels) {

    $semanticModelPath = $semanticModel.FullName

    # Remove .SemanticModel from folder name
    $projectName = $semanticModel.Name -replace '\.SemanticModel$', ''

    Write-Host ""
    Write-Host "========================================="
    Write-Host "Processing PBIP project:"
    Write-Host $projectName
    Write-Host "========================================="


    # ---------------------------------------------------
    # Deploy Semantic Model
    # ---------------------------------------------------

    Write-Host ""
    Write-Host "Deploying Semantic Model:"
    Write-Host $semanticModel.Name

    $semanticModelResult = Import-FabricItem `
        -workspaceId $WorkspaceId `
        -path $semanticModelPath

    if (-not $semanticModelResult) {
        throw "Semantic Model deployment failed for '$projectName'."
    }

    $semanticModelId = $semanticModelResult.id

    if ([string]::IsNullOrWhiteSpace($semanticModelId)) {
        throw "Unable to determine Semantic Model ID for '$projectName'."
    }

    Write-Host "Semantic Model deployment successful."
    Write-Host "Semantic Model ID: $semanticModelId"


    # ---------------------------------------------------
    # Find matching report
    # ---------------------------------------------------

    $reportFolderName = "$projectName.Report"

    $reportPath = Join-Path `
        $PSScriptRoot `
        $reportFolderName

    if (-not (Test-Path -LiteralPath $reportPath)) {

        Write-Warning "Matching report was not found:"
        Write-Warning $reportFolderName
        Write-Warning "Semantic Model was deployed without a report."

        continue
    }


    # ---------------------------------------------------
    # Deploy Report and bind to Semantic Model
    # ---------------------------------------------------

    Write-Host ""
    Write-Host "Deploying Report:"
    Write-Host $reportFolderName

    $reportProperties = @{
        semanticModelId = $semanticModelId
    }

    $reportResult = Import-FabricItem `
        -workspaceId $WorkspaceId `
        -path $reportPath `
        -itemProperties $reportProperties

    if (-not $reportResult) {
        throw "Report deployment failed for '$projectName'."
    }

    $reportId = $reportResult.id

    Write-Host "Report deployment successful."
    Write-Host "Report ID: $reportId"

    Write-Host ""
    Write-Host "Completed project:"
    Write-Host $projectName
}


# =======================================================
# Deployment completed
# =======================================================

Write-Host ""
Write-Host "========================================="
Write-Host "ALL PBIP PROJECTS DEPLOYED SUCCESSFULLY"
Write-Host "========================================="
