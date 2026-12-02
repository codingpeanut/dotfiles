#!/usr/bin/env bash
# ==============================================================================
# uninstall.sh - Safely uninstall and revert declarative dotfiles from local system
# ==============================================================================
set -eo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="${HOME}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

MODE="dotfiles"
DRY_RUN=false
FORCE=false

print_banner() {
    echo -e "${CYAN}${BOLD}"
    echo "=========================================================="
    echo "  Declarative Dotfiles - System Uninstaller"
    echo "=========================================================="
    echo -e "${NC}"
}

usage() {
    echo -e "使用方式: $0 [選項]"
    echo ""
    echo "選項:"
    echo "  --dotfiles, -d   僅還原 dotfiles 軟連結、恢復原始備份、重置 GNOME 設定 (預設)"
    echo "  --system, -s     僅移除本專案安裝的 GNOME 美化套件 (Fedora)"
    echo "  --all, -a        完整移除：還原 dotfiles + 移除 GNOME 美化系統套件"
    echo "  --dry-run, -n    預覽模式：僅顯示將執行的動作，不實際修改任何檔案"
    echo "  --force, -f      強制執行：不要求互動確認"
    echo "  --help, -h       顯示此說明訊息"
    echo ""
}

# Parse options
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dotfiles|-d)
            MODE="dotfiles"
            shift
            ;;
        --system|-s)
            MODE="system"
            shift
            ;;
        --all|-a)
            MODE="all"
            shift
            ;;
        --dry-run|-n)
            DRY_RUN=true
            shift
            ;;
        --force|-f)
            FORCE=true
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo -e "${RED}未知參數: $1${NC}"
            usage
            exit 1
            ;;
    esac
done

print_banner

if [ "$DRY_RUN" = true ]; then
    echo -e "${YELLOW}[!] 正在以預覽模式 (DRY-RUN) 執行，不會實際變更系統。${NC}\n"
fi

confirm_action() {
    local msg="$1"
    if [ "$FORCE" = true ] || [ "$DRY_RUN" = true ]; then
        return 0
    fi
    echo -en "${YELLOW}${BOLD}${msg} (y/N): ${NC}"
    read -r response
    case "$response" in
        [yY][eE][sS]|[yY])
            return 0
            ;;
        *)
            echo -e "${RED}已取消操作。${NC}"
            exit 0
            ;;
    esac
}

# ------------------------------------------------------------------------------
# 1. 停止桌面外殼與使用者層級服務
# ------------------------------------------------------------------------------
stop_services() {
    echo -e "${BLUE}==> [1/5] 檢查並停止殘留桌面服務與背景行程...${NC}"

    if [ "$DRY_RUN" = true ]; then
        echo "  [dry-run] 將終止殘留行程: niri, quickshell, qs, noctalia, waybar, mako"
        return 0
    fi

    # 舊架構殘留的桌面元件行程（GNOME Shell 由系統管理，無需在此停止）
    for proc in niri quickshell qs noctalia waybar mako; do
        if pgrep -x "$proc" >/dev/null 2>&1; then
            echo "  [-] 終止背景行程: $proc"
            killall "$proc" 2>/dev/null || true
        fi
    done

    echo -e "${GREEN}  [✓] 殘留桌面服務與行程已清理完畢。${NC}"
}

# ------------------------------------------------------------------------------
# 2. 解除 GNU Stow 軟連結與清理殘留 Link
# ------------------------------------------------------------------------------
remove_symlinks() {
    echo -e "${BLUE}==> [2/5] 解除所有 dotfiles 軟連結 (Unstow)...${NC}"

    # 若有 stow 指令，先執行正規 unstow
    if command -v stow >/dev/null 2>&1 && [ -d "$DOTFILES_DIR/stow" ]; then
        echo "  [-] 呼叫 GNU Stow 解除模組..."
        cd "$DOTFILES_DIR/stow"
        for pkg in */; do
            pkg_name="${pkg%/}"
            if [ "$DRY_RUN" = true ]; then
                echo "  [dry-run] stow -D -t $TARGET_HOME $pkg_name"
            else
                stow -v -D -t "$TARGET_HOME" "$pkg_name" 2>/dev/null || true
            fi
        done
        cd "$DOTFILES_DIR"
    fi

    # 安全機制：遍歷使用者家目錄中可能指向本 dotfiles 專案的軟連結並強制移除
    echo "  [-] 檢查並清除指向此專案目錄的剩餘軟連結..."
    
    # 檢查根目錄檔案
    local root_files=(".bashrc" ".vimrc" ".bash_profile" ".profile")
    for rf in "${root_files[@]}"; do
        local target_path="$TARGET_HOME/$rf"
        if [ -L "$target_path" ]; then
            local dest
            dest="$(readlink -f "$target_path" 2>/dev/null || true)"
            if [[ "$dest" == "$DOTFILES_DIR"* ]]; then
                if [ "$DRY_RUN" = true ]; then
                    echo "  [dry-run] 移除軟連結: $target_path -> $dest"
                else
                    echo "  [-] 移除軟連結: $target_path"
                    rm -f "$target_path"
                fi
            fi
        fi
    done

    # 檢查 ~/.config 與 ~/.local/bin 中的軟連結
    local search_dirs=("$TARGET_HOME/.config" "$TARGET_HOME/.local/bin" "$TARGET_HOME/.config/autostart" "$TARGET_HOME/.config/systemd/user")
    for sdir in "${search_dirs[@]}"; do
        if [ -d "$sdir" ]; then
            # 尋找第一層與第二層軟連結
            while IFS= read -r link; do
                if [ -L "$link" ]; then
                    local dest
                    dest="$(readlink -f "$link" 2>/dev/null || true)"
                    if [[ "$dest" == "$DOTFILES_DIR"* ]]; then
                        if [ "$DRY_RUN" = true ]; then
                            echo "  [dry-run] 移除軟連結: $link -> $dest"
                        else
                            echo "  [-] 移除軟連結: $link"
                            rm -f "$link"
                        fi
                    fi
                fi
            done < <(find "$sdir" -maxdepth 3 -type l 2>/dev/null)
        fi
    done

    echo -e "${GREEN}  [✓] 軟連結已成功解除。${NC}"
}

# ------------------------------------------------------------------------------
# 3. 還原原本備份的設定檔 (.bak)
# ------------------------------------------------------------------------------
restore_backups() {
    echo -e "${BLUE}==> [3/5] 檢查並還原原本系統備份檔案 (.bak)...${NC}"

    local backups=(
        "$TARGET_HOME/.bashrc.bak:$TARGET_HOME/.bashrc"
        "$TARGET_HOME/.vimrc.bak:$TARGET_HOME/.vimrc"
        "$TARGET_HOME/.config/fcitx5.bak:$TARGET_HOME/.config/fcitx5"
    )

    for item in "${backups[@]}"; do
        local src="${item%%:*}"
        local dst="${item##*:}"

        if [ -e "$src" ] || [ -L "$src" ]; then
            if [ -e "$dst" ] && [ ! -L "$dst" ]; then
                echo "  [!] 目標已存在，保留備份不覆蓋: $src"
            elif [ "$DRY_RUN" = true ]; then
                echo "  [dry-run] 還原備份: $src -> $dst"
            else
                echo "  [+] 還原備份: $src -> $dst"
                # 若目標仍為軟連結，先移除
                [ -L "$dst" ] && rm -f "$dst"
                mv -- "$src" "$dst"
            fi
        fi
    done

    # 還原 stow 衝突備份：只在原始目標不存在時還原，避免覆蓋使用者後來建立的檔案
    local bak dst
    while IFS= read -r -d '' bak; do
        dst="${bak%.bak}"
        if [ -e "$dst" ] || [ -L "$dst" ]; then
            echo "  [!] 目標已存在，保留備份不覆蓋: $bak"
        elif [ "$DRY_RUN" = true ]; then
            echo "  [dry-run] 還原備份: $bak -> $dst"
        else
            echo "  [+] 還原備份: $bak -> $dst"
            mv -- "$bak" "$dst"
        fi
    done < <(find "$TARGET_HOME/.config" "$TARGET_HOME/.local" -maxdepth 6 -name '*.bak' -type f -print0 2>/dev/null)

    # 若 ~/.bashrc 遺失且無備份，嘗試從 /etc/skel/.bashrc 還原
    if [ ! -f "$TARGET_HOME/.bashrc" ] && [ -f "/etc/skel/.bashrc" ]; then
        if [ "$DRY_RUN" = true ]; then
            echo "  [dry-run] 從 /etc/skel/.bashrc 建立預設 ~/.bashrc"
        else
            echo "  [+] 未檢測到 ~/.bashrc 備份，正在從 /etc/skel/.bashrc 復原預設值..."
            cp /etc/skel/.bashrc "$TARGET_HOME/.bashrc"
        fi
    fi

    echo -e "${GREEN}  [✓] 原始備份已還原。${NC}"
}

# ------------------------------------------------------------------------------
# 4. 清理本套件專用生成的二進位檔與快取目錄
# ------------------------------------------------------------------------------
cleanup_artifacts() {
    echo -e "${BLUE}==> [4/5] 清理 GNOME 專用檔案、擴充與設定...${NC}"

    # 1. 只移除本 repo 宣告的 GNOME Shell 擴充，保留使用者自行安裝的擴充
    local gext_dir="$TARGET_HOME/.local/share/gnome-shell/extensions"
    local declared_exts=()
    while IFS= read -r uuid; do
        [ -n "$uuid" ] || continue
        declared_exts+=("$uuid")
    done < <(grep -hvE '^[[:space:]]*(#|$)' "$DOTFILES_DIR/gnome/extensions.txt" "$DOTFILES_DIR/gnome/extensions-local.txt" 2>/dev/null || true)

    if [ ${#declared_exts[@]} -gt 0 ] && [ -d "$gext_dir" ]; then
        for uuid in "${declared_exts[@]}"; do
            local ext_path="$gext_dir/$uuid"
            if [ -e "$ext_path" ] || [ -L "$ext_path" ]; then
                if [ "$DRY_RUN" = true ]; then
                    echo "  [dry-run] 移除擴充: $ext_path"
                else
                    echo "  [-] 移除擴充: $uuid"
                    rm -rf "$ext_path"
                fi
            fi
        done
    fi

    if command -v pipx >/dev/null 2>&1 && pipx list 2>/dev/null | grep -q "gnome-extensions-cli"; then
        if [ "$DRY_RUN" = true ]; then
            echo "  [dry-run] pipx uninstall gnome-extensions-cli"
        else
            echo "  [-] 移除 gext (gnome-extensions-cli)"
            pipx uninstall gnome-extensions-cli 2>/dev/null || true
        fi
    fi

    # 2. 重置 GNOME 設定回預設值 (dconf)
    if command -v dconf >/dev/null 2>&1; then
        if [ "$DRY_RUN" = true ]; then
            echo "  [dry-run] dconf reset -f /org/gnome/  (還原 GNOME 預設外觀) "
        elif confirm_action "是否將 GNOME 設定 (dconf /org/gnome/) 重置為系統預設值？"; then
            echo "  [-] 重置 GNOME dconf 設定..."
            dconf reset -f /org/gnome/ 2>/dev/null || true
        fi
    fi

    # 3. 移除本專案安裝的主題、快取與殘留檔案
    local items_to_clean=(
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Light"
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Light-hdpi"
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Light-xhdpi"
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Dark"
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Dark-hdpi"
        "$TARGET_HOME/.local/share/themes/Colloid-Grey-Dark-xhdpi"
        "$TARGET_HOME/.local/share/icons/Bibata-Modern-Ice"
        "$TARGET_HOME/.cache/dotfiles-src"
        "$TARGET_HOME/.config/systemd/user/gnome-software.service.d/50-priority.conf"
    )

    for path in "${items_to_clean[@]}"; do
        if [ -e "$path" ] || [ -L "$path" ]; then
            if [ "$DRY_RUN" = true ]; then
                echo "  [dry-run] 移除檔案/目錄: $path"
            else
                echo "  [-] 移除: $path"
                rm -rf "$path"
            fi
        fi
    done

    # 4. 清理殘留的空目錄 (若為空才刪除)
    local empty_dirs=(
        "$TARGET_HOME/.config/niri"
        "$TARGET_HOME/.config/noctalia"
        "$TARGET_HOME/.config/quickshell"
        "$TARGET_HOME/.config/waybar"
        "$TARGET_HOME/.config/mako"
        "$TARGET_HOME/.config/fuzzel"
        "$TARGET_HOME/.config/wlogout"
        "$TARGET_HOME/.config/systemd/user/gnome-software.service.d"
    )
    for ed in "${empty_dirs[@]}"; do
        if [ -d "$ed" ] && [ -z "$(ls -A "$ed" 2>/dev/null)" ]; then
            if [ "$DRY_RUN" = true ]; then
                echo "  [dry-run] 移除空白設定資料夾: $ed"
            else
                rmdir "$ed" 2>/dev/null || true
            fi
        fi
    done

    echo -e "${GREEN}  [✓] GNOME 專用檔案與設定清理完畢。${NC}"
}

# ------------------------------------------------------------------------------
# 5. 系統層級移除 (Fedora RPMs, COPR 與 Flatpaks)
# ------------------------------------------------------------------------------
remove_system_packages() {
    echo -e "${BLUE}==> [5/5] 系統套件與 COPR 軟體庫清理...${NC}"

    if ! command -v dnf >/dev/null 2>&1; then
        echo -e "${YELLOW}  [i] 非 Fedora/DNF 系統，跳過 DNF 套件清理。${NC}"
        return 0
    fi

    # 本專案額外安裝的 GNOME 美化套件（保留 GNOME 核心與共用工具）
    local rice_pkgs=("gnome-tweaks" "sassc" "gtk-murrine-engine" "papirus-icon-theme" "rsms-inter-fonts" "gnome-rounded-blur")
    local copr_repos=("atim/starship" "ublue-os/packages")

    if [ "$DRY_RUN" = true ]; then
        echo "  [dry-run] 將移除專用 RPM 套件: ${rice_pkgs[*]}"
        [ ${#copr_repos[@]} -gt 0 ] && echo "  [dry-run] 將停用 COPR: ${copr_repos[*]}"
        return 0
    fi

    echo -e "${YELLOW}即將清理本專案安裝之 GNOME 美化套件 (主題引擎, 圖示, 游標, UI 字型)。${NC}"
    echo -e "${YELLOW}注意：GNOME 核心、共用工具 (git, kitty, fcitx5, neovim...) 與 Flatpak 將保留。${NC}"

    if confirm_action "是否繼續移除 GNOME 美化 RPM 套件？"; then
        echo "  [-] 移除 RPM 套件: ${rice_pkgs[*]}..."
        sudo dnf remove -y "${rice_pkgs[@]}" 2>/dev/null || true

        if [ ${#copr_repos[@]} -gt 0 ]; then
            echo "  [-] 停用專用 COPR 軟體庫..."
            for repo in "${copr_repos[@]}"; do
                sudo dnf copr disable -y "$repo" 2>/dev/null || true
            done
        fi

        if [ -f "/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:ublue-os:packages.repo" ]; then
            echo "  [-] 移除 ublue-os/packages COPR 定義檔..."
            sudo rm -f "/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:ublue-os:packages.repo"
        fi
        echo -e "${GREEN}  [✓] 系統專用套件已移除。${NC}"
    fi

    # 還原 GDM 登入畫面美化（若曾以 just gdm-theme 套用）
    if [ -f /var/lib/dotfiles-gdm/applied.sha256 ] && [ -x "$DOTFILES_DIR/scripts/gdm-theme.sh" ]; then
        if confirm_action "偵測到 GDM 登入畫面美化，是否還原原廠？（需重啟 GDM 才生效）"; then
            echo "  [-] 還原 GDM 登入畫面..."
            sudo bash "$DOTFILES_DIR/scripts/gdm-theme.sh" --reset --no-restart || true
        fi
    fi

    # 詢問是否移除使用者 Flatpak (若由 just flatpaks 安裝)
    if command -v flatpak >/dev/null 2>&1; then
        local flatpaks=("com.discordapp.Discord" "com.mattjakeman.ExtensionManager")
        for app in "${flatpaks[@]}"; do
            if flatpak list --user 2>/dev/null | grep -q "$app"; then
                if confirm_action "檢測到經由本專案安裝的使用者 Flatpak ($app)，是否一併移除？"; then
                    echo "  [-] 移除 Flatpak: $app..."
                    flatpak uninstall --user -y "$app" 2>/dev/null || true
                fi
            fi
        done
    fi
}

# ------------------------------------------------------------------------------
# Main Flow
# ------------------------------------------------------------------------------
case "$MODE" in
    dotfiles)
        confirm_action "即將在本地電腦解除 dotfiles 軟連結、還原備份設定並重置 GNOME 設定。是否確認執行？"
        stop_services
        remove_symlinks
        restore_backups
        cleanup_artifacts
        echo ""
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        echo -e "${GREEN}${BOLD}  Dotfiles 已成功完全復原與解除！${NC}"
        echo -e "${GREEN}${BOLD}  原始設定與備份檔案已還原回 \$HOME。${NC}"
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        ;;
    system)
        confirm_action "即將移除本專案安裝之 GNOME 美化相關 RPM 套件。是否確認執行？"
        remove_system_packages
        echo ""
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        echo -e "${GREEN}${BOLD}  系統層級桌面套件與 COPR 軟體庫已清理完成！${NC}"
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        ;;
    all)
        confirm_action "即將在本地電腦完全捨棄並移除此套件的所有設定、軟連結與專屬系統套件。是否確認執行？"
        stop_services
        remove_symlinks
        restore_backups
        cleanup_artifacts
        remove_system_packages
        echo ""
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        echo -e "${GREEN}${BOLD}  本套件已完全從本地電腦捨棄並解除安裝完畢！${NC}"
        echo -e "${GREEN}${BOLD}==========================================================${NC}"
        ;;
esac
