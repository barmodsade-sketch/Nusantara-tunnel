#!/usr/bin/env bash
# Pustaka tampilan step-by-step (di-source oleh setup.sh dan update.sh).
# Variabel dari pemanggil: TOTAL_STEPS, INSTALL_LOG, IS_TTY (1 = terminal interaktif)
# run_step "Judul" <path-skrip | nama-fungsi> [fatal=1|0]
# VERBOSE=1 menampilkan output mentah langsung di layar.

GREEN="${GREEN:-\033[0;32m}"; CYAN="${CYAN:-\033[0;36m}"
YELLOW="${YELLOW:-\033[0;33m}"; RED="${RED:-\033[0;31m}"; NC="${NC:-\033[0m}"
BOLD='\033[1m'; DIM='\033[2m'
TOTAL_STEPS="${TOTAL_STEPS:-1}"
STEP_NO=0
IS_TTY="${IS_TTY:-0}"
INSTALL_LOG="${INSTALL_LOG:-/tmp/tunnel-install.log}"
BAR_HEAVY="$(printf '━%.0s' $(seq 1 52))"
BAR_THIN="$(printf '─%.0s' $(seq 1 52))"

_step_exec() {
    if declare -F "$1" >/dev/null 2>&1; then "$1"; else bash "$1"; fi
}

run_step() {
    local title="$1" script="$2" fatal="${3:-1}"
    local slog rc=0 start=$SECONDS dur pid i=0
    local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
    STEP_NO=$((STEP_NO + 1))
    slog="/tmp/tunnel-step-${STEP_NO}.log"

    echo ""
    echo -e "${CYAN}┌$(printf '─%.0s' $(seq 1 50))┐${NC}"
    printf "${CYAN}│${NC} ${BOLD}%-48.48s${NC} ${CYAN}│${NC}\n" "STEP ${STEP_NO}/${TOTAL_STEPS}  ${title}"
    echo -e "${CYAN}└$(printf '─%.0s' $(seq 1 50))┘${NC}"

    if [[ "${VERBOSE:-0}" == "1" ]]; then
        local had_e=0
        [[ $- == *e* ]] && had_e=1
        set +e
        _step_exec "$script" 2>&1 | tee "$slog"
        rc=${PIPESTATUS[0]}
        (( had_e )) && set -e
    else
        _step_exec "$script" >"$slog" 2>&1 &
        pid=$!
        if [[ "$IS_TTY" -eq 1 ]]; then
            while kill -0 "$pid" 2>/dev/null; do
                printf "\r  ${CYAN}%s${NC} %s ${DIM}(%ds)${NC}\033[K" "${frames[i % 10]}" "$title" "$((SECONDS - start))"
                i=$((i + 1)); sleep 0.12
            done
            printf "\r\033[K"
        fi
        wait "$pid" || rc=$?
    fi
    cat "$slog" >> "$INSTALL_LOG" 2>/dev/null || true
    dur=$((SECONDS - start))

    if [[ $rc -eq 0 ]]; then
        if [[ "${VERBOSE:-0}" != "1" ]]; then
            grep -E '^\S*\[(\+|!)\]|dilewati' "$slog" 2>/dev/null | sed 's/^/    /' | head -n 6 || true
        fi
        echo -e "${GREEN}${BAR_HEAVY}${NC}"
        echo -e "  ${GREEN}${BOLD}✔ INSTALL SUCCESS${NC}  ${title}  ${DIM}(${dur}s)${NC}"
        echo -e "${DIM}${BAR_THIN}${NC}"
    elif [[ "$fatal" == "0" ]]; then
        echo -e "${YELLOW}${BAR_HEAVY}${NC}"
        echo -e "  ${YELLOW}${BOLD}⚠ SKIPPED${NC}  ${title}  ${DIM}(exit ${rc}, lanjut)${NC}"
        echo -e "${DIM}${BAR_THIN}${NC}"
    else
        echo -e "${RED}${BAR_HEAVY}${NC}"
        echo -e "  ${RED}${BOLD}✘ INSTALL FAILED${NC}  ${title}  ${DIM}(exit ${rc})${NC}"
        echo -e "${RED}${BAR_HEAVY}${NC}"
        echo -e "${YELLOW}Log terakhir step ini:${NC}"
        tail -n 25 "$slog" | sed 's/^/  | /'
        echo -e "\nLog lengkap: ${INSTALL_LOG} dan ${slog}"
        exit "$rc"
    fi
}
