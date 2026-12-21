#!/usr/bin/env bash
# vault-lib.sh — fonctions communes aux hooks du plugin second-cerveau. Sourcé, jamais exécuté.
#
# Un vault = un dossier contenant `_Meta/`. Hors vault ou dossier relié, les hooks restent silencieux.
#
# Config optionnelle : `{vault}/_Meta/hooks.conf` (KEY=VALUE, une par ligne, # commentaires) :
#   EXCLUDE=20-Areas/donnees-importees,outillage     chemins relatifs (préfixes) ignorés par H1 santé et H2 garde-fou écriture
#   INBOX_STALE_DAYS=14             seuil d'ancienneté d'une note d'Inbox (H1)
#   APPROVE_EXTERNAL_IMPORTS=0      H3 : ne plus approuver soi-même les imports du vault dans ~/.claude.json
#   SYNC_MIN_KB=40                  H4 : Ko de transcript écrits depuis le dernier sync avant de rappeler sync-vault
#   SYNC_MIN_MINUTES=20             H4 : minutes écoulées depuis le dernier sync (les deux seuils doivent être atteints)
#   SYNC_NUDGE=0|vault              H4 : 0 = aucun rappel ; vault = rappel depuis le vault seulement, pas depuis les dossiers de travail
#   SYNC_NUDGE_WORKTREES=1          H4 : rappeler aussi depuis un worktree git lié
#   AUDIT_REMINDER_DAYS=30          H1 : âge du dernier rapport audit-vault au-delà duquel le bilan le signale (0 coupe le rappel)
#   UPGRADE_REMINDER=0              H1 : ne plus signaler une mise à niveau disponible (fiche d'installation absente, gabarits changés)
#   JOURNAL_ROTATION=1              vault-journal.py : autorise la rotation écrite des journaux de fiche (0 par défaut)
#   JOURNAL_MAX_KB_{TYPE}=Ko        budget de taille par type de fiche (AREA=20, PROJECT=30 par défaut) ; H1 signale le dépassement
#   JOURNAL_MAX_KB=30               budget des autres types, seulement pour une fiche qui a une section de journal
#   JOURNAL_SECTIONS=Journal        sections rotables (liste blanche) ; tout le reste de la fiche est protégé
#   JOURNAL_KEEP=5                  entrées les plus récentes jamais déplacées, par section
#   MEMORY_MAX_LINES=120            vault-memory.py : budget de l'index MEMORY.md en lignes (plafond Claude Code : 200)
#   MEMORY_MAX_KB=16                budget de l'index en milliers de caractères (plafond Claude Code : 25 000) ; H1 signale le dépassement
#   MEMORY_CURATION_DAYS=30         curation complète due par sync-vault au-delà de ce délai depuis la dernière sauvegarde

# vault_root <chemin> → imprime la racine du vault contenant <chemin>, rien si aucune. Remonte jusqu'à /.
vault_root() {
  local d="$1"
  [ -n "$d" ] || return 1
  [ -d "$d" ] || d="$(dirname "$d")"
  while [ "$d" != / ] && [ -n "$d" ]; do
    [ -d "$d/_Meta" ] && { printf '%s\n' "$d"; return 0; }
    d="$(dirname "$d")"
  done
  return 1
}

# vault_conf <racine> <clé> <défaut> → valeur de la clé dans _Meta/hooks.conf, sinon le défaut.
vault_conf() {
  local f="$1/_Meta/hooks.conf" v
  [ -f "$f" ] && v="$(sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$f" | tail -1 | sed 's/[[:space:]]*#.*$//; s/[[:space:]]*$//')"
  printf '%s\n' "${v:-$3}"
}

# stdin_field <clé JSON de premier niveau ou tool_input.x> → valeur (chaîne vide si absente).
stdin_field() {
  printf '%s' "$HOOK_INPUT" | python3 -c '
import sys, json
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
k = sys.argv[1]
if k.startswith("tool_input."):
    d = d.get("tool_input") or {}; k = k.split(".", 1)[1]
v = d.get(k, "")
print(v if isinstance(v, str) else "")' "$1" 2>/dev/null
}

# Codex peut hériter du CLAUDE_PROJECT_DIR d'une autre session.
vault_session_dir() {
  local cwd
  cwd="$(stdin_field cwd)"
  cwd="${cwd:-${CLAUDE_PROJECT_DIR:-}}"
  [[ "$cwd" = /* ]] && printf '%s\n' "$cwd"
}

# Pose MODE, VAULT, SHEET, REPO et SKIP_NUDGE pour les hooks H1 et H4.
vault_sync_scope() {
  local resolved gd gcd
  [ -n "$1" ] || return 1
  resolved="$(python3 "$(dirname "$0")/vault-resolve.py" --shell "$1" 2>/dev/null)" || return 1
  eval "$resolved" || return 1
  case "$MODE" in vault|projet) ;; *) return 1 ;; esac
  case "$(vault_conf "$VAULT" SYNC_NUDGE 1)" in
    0|off|false|no|non) return 1 ;;
    vault) [ "$MODE" = vault ] || return 1 ;;
  esac
  SKIP_NUDGE=0
  if [ "$MODE" = projet ] && [ "$(vault_conf "$VAULT" SYNC_NUDGE_WORKTREES 0)" != 1 ]; then
    gd="$(git -C "$1" rev-parse --git-dir 2>/dev/null)"
    gcd="$(git -C "$1" rev-parse --git-common-dir 2>/dev/null)"
    if [ -n "$gd" ] && [ -n "$gcd" ] && [ "$(cd "$1" && cd "$gd" && pwd -P)" != "$(cd "$1" && cd "$gcd" && pwd -P)" ]; then
      SKIP_NUDGE=1
    fi
  fi
}
