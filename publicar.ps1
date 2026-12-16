# =====================================================================
# EG Tiempo Real · publicar en producción (GitHub Pages)
# Uso (PowerShell):   cd D:\eg-tiempo-real ;  powershell -ExecutionPolicy Bypass -File .\publicar.ps1
# =====================================================================
# Git escribe mensajes normales por la salida de error: no se trata como fallo; se comprueba $LASTEXITCODE
$ErrorActionPreference = 'Continue'
$repo   = 'https://github.com/joseeko2006/eg-tiempo-real.git'
$web    = 'https://joseeko2006.github.io/eg-tiempo-real/'
Set-Location $PSScriptRoot

function Ok($m){ Write-Host "  [OK] $m" -ForegroundColor Green }
function Aviso($m){ Write-Host "  [!]  $m" -ForegroundColor Yellow }
function Fallo($m){ Write-Host "  [X]  $m" -ForegroundColor Red; exit 1 }

Write-Host "`n1. Comprobando la configuración (config.js)" -ForegroundColor Cyan
if (-not (Test-Path .\config.js)) { Fallo 'Falta config.js. Copie config.ejemplo.js como config.js y rellénelo.' }
$cfg = Get-Content .\config.js -Raw -Encoding UTF8
if ($cfg -match 'CARTO_KEY:\s*"[^"]+"') { Ok 'Clave de mapas CARTO presente' } else { Fallo 'Falta CARTO_KEY en config.js (sin ella el mapa se bloquea).' }
if ($cfg -match 'SUPABASE_URL:\s*"https://[^"]+"' -and $cfg -match 'SUPABASE_ANON_KEY:\s*"[^"]+"') { Ok 'Base de datos Supabase configurada: modo PRODUCCIÓN' }
else { Aviso 'SUPABASE_URL / SUPABASE_ANON_KEY vacíos: la web se publicará en MODO DEMO (cada teléfono solo ve sus propios datos).' }
if ($cfg -notmatch 'APP_URL:\s*"https?://') { Aviso "APP_URL vacío. Recomendado: APP_URL: `"$web`"" }

Write-Host "`n2. Preparando Git" -ForegroundColor Cyan
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Fallo 'Git no está instalado: https://git-scm.com/download/win' }
if (-not (git config user.email)) { Fallo 'Configure su identidad: git config --global user.name "Su nombre" ; git config --global user.email "su@correo"' }
if (-not (Test-Path .\.git)) { git init | Out-Null; Ok 'Repositorio creado' }
git branch -M main
$remotes = git remote
if ($remotes -contains 'origin') { git remote set-url origin $repo } else { git remote add origin $repo }
Ok "Destino: $repo"

Write-Host "`n3. Guardando los cambios" -ForegroundColor Cyan
git add -A
$pend = git status --porcelain
if ($pend) { git commit -m ("Publicación " + (Get-Date -Format 'yyyy-MM-dd HH:mm')) | Out-Null; Ok 'Cambios guardados' } else { Ok 'No había cambios nuevos' }

Write-Host "`n4. Subiendo a GitHub" -ForegroundColor Cyan
cmd /c "git fetch origin 2>nul"
$remoto = git rev-parse --verify --quiet origin/main
if ($remoto) {
  cmd /c "git merge-base --is-ancestor origin/main HEAD"
  if ($LASTEXITCODE -ne 0) {
    $n = [int](git rev-list --count origin/main)
    if ($n -le 1) { Aviso 'GitHub solo tiene el README inicial: se sustituye por la app.'; cmd /c "git push -u origin main --force-with-lease 2>&1" }
    else { Fallo 'GitHub tiene cambios que no están en este PC. Ejecute: git pull --rebase origin main  y vuelva a lanzar el script.' }
  } else { cmd /c "git push -u origin main 2>&1" }
} else { cmd /c "git push -u origin main 2>&1" }
if ($LASTEXITCODE -ne 0) { Fallo 'La subida falló. Revise el mensaje de Git de arriba.' }
Ok 'Código publicado en GitHub'

Write-Host "`n5. Siguiente paso (solo la primera vez)" -ForegroundColor Cyan
Write-Host "  GitHub > repositorio eg-tiempo-real > Settings > Pages > Branch: main  /  (root) > Save"
Write-Host "  En 1-2 minutos la app estará en: $web" -ForegroundColor Green
Write-Host ""
