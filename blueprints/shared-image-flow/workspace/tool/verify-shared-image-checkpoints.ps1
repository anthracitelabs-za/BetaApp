#Requires -Version 7.3
$ErrorActionPreference = 'Stop'
$bundle = 'blueprints/shared-image-flow'
$baseline = 'bc5e738ff41f24de7fedf9c37e488beac6a65b03'
$canonical = @(Get-Content -Raw -LiteralPath (Join-Path $bundle 'tasks.json') | ConvertFrom-Json)
$progress = @(Get-Content -Raw -LiteralPath '.architect/shared-image-flow/tasks.json' | ConvertFrom-Json)
if ($canonical.Count -ne 3 -or $progress.Count -ne $canonical.Count) {
    throw 'Expected three shared-image checkpoint records.'
}
$previous = $baseline
for ($index = 0; $index -lt $canonical.Count; $index++) {
    $expected = $canonical[$index]
    $actual = $progress[$index]
    if ($actual.status -cne 'done') { throw "Task $($expected.id) is not done." }
    $actual.status = 'pending'
    if (($actual | ConvertTo-Json -Depth 10 -Compress) -cne ($expected | ConvertTo-Json -Depth 10 -Compress)) {
        throw "Task $($expected.id) differs from the approved baseline."
    }
    $ref = 'refs/tags/' + $expected.checkpoint + '^{commit}'
    $commit = git rev-parse --verify $ref
    if ($LASTEXITCODE -ne 0) { throw "Missing checkpoint $($expected.checkpoint)." }
    git merge-base --is-ancestor $previous $commit
    if ($LASTEXITCODE -ne 0 -or $commit -ceq $previous) { throw 'Checkpoint order is invalid.' }
    git merge-base --is-ancestor $commit HEAD
    if ($LASTEXITCODE -ne 0) { throw "Checkpoint $($expected.checkpoint) is outside the current branch." }
    $files = @(git diff-tree --root --no-commit-id --name-only -r $commit)
    if ($LASTEXITCODE -ne 0 -or $files.Count -ne $expected.files.Count -or @($files | Where-Object { $_ -cnotin $expected.files }).Count) {
        throw "Checkpoint $($expected.checkpoint) differs from the task file scope."
    }
    $previous = $commit
}
Write-Output 'Shared-image checkpoint verification passed.'
