#!/usr/bin/env bash
# Copyright (C) 2026 faryx (https://github.com/faryx)
# SPDX-License-Identifier: Apache-2.0
# 05_patch_kernel.sh — Idempotently patch Sony sdm845 (Linux 4.9.227) kernel with
# BakaSU (main, latest) + SUSFS (kernel-4.9-v2), Re:Kernel, le9uo, and LZ4KDR.
set -euo pipefail

ROM_DIR="${ROM_DIR:-$HOME/arrow13-hk}"
PATCH_DIR="${PATCH_DIR:-$HOME/xz3_build/kernel_patches}"

usage() {
    cat <<'EOF'
Usage: 05_patch_kernel.sh [OPTIONS]

Idempotently applies BakaSU (main, latest) + SUSFS (kernel-4.9-v2), Re:Kernel
(4.9.227-adapted), le9uo (4.9.227 struct page / shrink_page_list / shrink_node_memcgs),
and LZ4KDR (crypto_comp + zram backend for 4.9.227) to the Sony sdm845
kernel tree, and updates arch/arm64/configs/tama_akatsuki_defconfig.

Options (or set matching environment variables):
  --rom-dir <PATH>     Kernel ROM root containing kernel/sony/sdm845
                       (default: ~/arrow13-hk, env: ROM_DIR)
  --patch-dir <PATH>   Directory containing cloned patch repositories
                       (default: ~/xz3_build/kernel_patches, env: PATCH_DIR)
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --rom-dir)
            [[ $# -ge 2 ]] || { echo "Error: --rom-dir requires a path." >&2; exit 1; }
            ROM_DIR="$2"
            shift 2
            ;;
        --patch-dir)
            [[ $# -ge 2 ]] || { echo "Error: --patch-dir requires a path." >&2; exit 1; }
            PATCH_DIR="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERR]  %s\n' "$*" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || die "python3 is required."
command -v patch   >/dev/null 2>&1 || die "patch is required."

K="${ROM_DIR}/kernel/sony/sdm845"
DEFCONFIG="${K}/arch/arm64/configs/tama_akatsuki_defconfig"

[[ -d "$K" ]] || die "Kernel directory not found: ${K}. Run scripts/02_sync_source.sh first."

# Ensure patch repositories exist (clone if missing on VPS)
mkdir -p "$PATCH_DIR"
if [[ ! -d "$PATCH_DIR/BakaSU" && -d "$PATCH_DIR/ReSukiSU" ]]; then
    ln -sfn ReSukiSU "$PATCH_DIR/BakaSU"
fi
if [[ ! -d "$PATCH_DIR/BakaSU" ]]; then
    log "Cloning BakaSU (main, latest) into ${PATCH_DIR}/BakaSU..."
    git clone --depth 1 -b main https://github.com/Baka-SU/BakaSU.git "$PATCH_DIR/BakaSU" 2>/dev/null \
        || git clone --depth 1 https://github.com/Baka-SU/BakaSU.git "$PATCH_DIR/BakaSU" 2>/dev/null \
        || die "Missing ${PATCH_DIR}/BakaSU and failed to clone."
else
    log "Updating BakaSU to latest main..."
    git -C "$PATCH_DIR/BakaSU" fetch origin main --depth 1 2>/dev/null || true
    git -C "$PATCH_DIR/BakaSU" checkout -q main 2>/dev/null || true
    git -C "$PATCH_DIR/BakaSU" reset -q --hard origin/main 2>/dev/null || true
fi
if [[ ! -d "$PATCH_DIR/susfs4ksu-4.9" ]]; then
    log "Cloning susfs4ksu-4.9 (kernel-4.9-v2) into ${PATCH_DIR}/susfs4ksu-4.9..."
    git clone --depth 1 -b kernel-4.9-v2 https://github.com/wxx9248/susfs4ksu.git "$PATCH_DIR/susfs4ksu-4.9" 2>/dev/null \
        || git clone --depth 1 https://github.com/wxx9248/susfs4ksu.git "$PATCH_DIR/susfs4ksu-4.9" \
        || die "Missing ${PATCH_DIR}/susfs4ksu-4.9 and failed to clone."
fi

# ---------------------------------------------------------------------------
# Step 1: BakaSU (main, latest) + SUSFS (kernel-4.9-v2) + 4.9.227 getname_flags fix
# ---------------------------------------------------------------------------
log "Step 1: Applying BakaSU (main, latest) and SUSFS (kernel-4.9-v2)..."

# Always refresh baked KernelSU from PATCH_DIR (picks up upstream updates)
if [[ -d "$PATCH_DIR/BakaSU/.git" ]]; then
    log "Refreshing BakaSU source to latest main..."
    git -C "$PATCH_DIR/BakaSU" fetch origin main --depth 1 2>/dev/null || true
    git -C "$PATCH_DIR/BakaSU" checkout -q main 2>/dev/null || true
    git -C "$PATCH_DIR/BakaSU" reset -q --hard origin/main 2>/dev/null || true
fi
if [[ ! -d "$K/KernelSU" ]]; then
    log "Installing BakaSU into ${K}/KernelSU..."
    cp -a "$PATCH_DIR/BakaSU" "$K/KernelSU"
else
    log "Syncing BakaSU updates into ${K}/KernelSU..."
    rsync -a --delete --exclude=".git/" --exclude="/.git" "$PATCH_DIR/BakaSU/" "$K/KernelSU/"
    if [[ ! -d "$K/KernelSU/.git" ]]; then
        log "Restoring KernelSU git metadata for version tracking..."
        git -C "$PATCH_DIR/BakaSU" rev-parse HEAD > "$K/KernelSU/.bakasu_upstream_rev" 2>/dev/null || true
    else
        git -C "$K/KernelSU" fetch origin main --depth 1 2>/dev/null || true
        git -C "$K/KernelSU" checkout -q main 2>/dev/null || true
        git -C "$K/KernelSU" reset -q --hard origin/main 2>/dev/null || true
    fi
fi

if [[ -d "$K/KernelSU/kernel" ]]; then
    if [[ -L "$K/drivers/kernelsu" || ! -e "$K/drivers/kernelsu" ]]; then
        ln -sfn ../KernelSU/kernel "$K/drivers/kernelsu"
    fi
fi

if ! grep -qF 'obj-$(CONFIG_KSU) += kernelsu/' "$K/drivers/Makefile" 2>/dev/null; then
    printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$K/drivers/Makefile"
fi

if ! grep -qF 'source "drivers/kernelsu/Kconfig"' "$K/drivers/Kconfig" 2>/dev/null; then
    python3 - "$K/drivers/Kconfig" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    lines = f.readlines()
inserted = False
for i in range(len(lines) - 1, -1, -1):
    if lines[i].strip() == "endmenu":
        lines.insert(i, 'source "drivers/kernelsu/Kconfig"\n')
        inserted = True
        break
if not inserted:
    if lines and not lines[-1].endswith("\n"):
        lines[-1] += "\n"
    lines.append('source "drivers/kernelsu/Kconfig"\n')
with open(path, "w", encoding="utf-8") as f:
    f.writelines(lines)
PYEOF
fi

SUSFS_KP="${PATCH_DIR}/susfs4ksu-4.9/kernel_patches"
[[ -d "$SUSFS_KP" ]] || die "Missing SUSFS kernel_patches directory: ${SUSFS_KP}"

mkdir -p "$K/fs" "$K/include/linux"
[[ -f "$SUSFS_KP/fs/susfs.c" ]] && cp -f "$SUSFS_KP/fs/susfs.c" "$K/fs/susfs.c"
[[ -f "$SUSFS_KP/include/linux/susfs.h" ]] && cp -f "$SUSFS_KP/include/linux/susfs.h" "$K/include/linux/susfs.h"
[[ -f "$SUSFS_KP/include/linux/susfs_def.h" ]] && cp -f "$SUSFS_KP/include/linux/susfs_def.h" "$K/include/linux/susfs_def.h"
if [[ -f "$SUSFS_KP/include/linux/susfs_framework.h" ]]; then
    cp -f "$SUSFS_KP/include/linux/susfs_framework.h" "$K/include/linux/susfs_framework.h"
fi

if [[ -d "$SUSFS_KP/KernelSU" && -d "$K/KernelSU/kernel" ]]; then
    cp -af "$SUSFS_KP/KernelSU/." "$K/KernelSU/kernel/"
fi

if ! grep -qF 'susfs.o' "$K/fs/Makefile" 2>/dev/null; then
    # Pre-adapt 3 files for 4.9.227 so 50_add_susfs_in_kernel-4.9.patch applies with 0 rejects:
    # 1. fs/notify/fdinfo.c: 4.9 has 5-arg ignored_mask:%x instead of 6.x's ignored_mask:0
    python3 - "$K/fs/notify/fdinfo.c" <<'PYEOF'
import re, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
if "inotify_mark_user_mask" not in s:
    s = s.replace(
        "#if defined(CONFIG_INOTIFY_USER) || defined(CONFIG_FANOTIFY)",
        "#if defined(CONFIG_INOTIFY_USER) || defined(CONFIG_FANOTIFY)\nstatic inline u32 inotify_mark_user_mask(struct fsnotify_mark *mark) { return mark->mask & IN_ALL_EVENTS; }",
        1,
    )
s = re.sub(
    r"\t\t/\*\n\t\t \* IN_ALL_EVENTS.*?mark->ignored_mask\);",
    '\t\tseq_printf(m, "inotify wd:%x ino:%lx sdev:%x mask:%x ignored_mask:0 ",\\n\t\t\t   inode_mark->wd, inode->i_ino, inode->i_sb->s_dev,\\n\t\t\t   mark->mask & IN_ALL_EVENTS);',
    s,
    flags=re.DOTALL,
)
open(p, "w", encoding="utf-8").write(s)
PYEOF

    # 2. fs/proc/cmdline.c: write 4.9.227 version directly with SUSFS spoof hook
    cat > "$K/fs/proc/cmdline.c" <<'CEOF'
#include <linux/fs.h>
#include <linux/init.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>

#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
extern struct static_key_false susfs_is_fake_cmdline_or_bootconfig_buffer_set;
extern void susfs_spoof_cmdline_or_bootconfig(struct seq_file *m);
#endif

static int cmdline_proc_show(struct seq_file *m, void *v)
{
#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
	if (static_branch_likely(&susfs_is_fake_cmdline_or_bootconfig_buffer_set)) {
		susfs_spoof_cmdline_or_bootconfig(m);
		return 0;
	}
#endif
	seq_printf(m, "%s\n", saved_command_line);
	return 0;
}

static int cmdline_proc_open(struct inode *inode, struct file *file)
{
	return single_open(file, cmdline_proc_show, NULL);
}

static const struct file_operations cmdline_proc_fops = {
	.open		= cmdline_proc_open,
	.read		= seq_read,
	.llseek		= seq_lseek,
	.release	= single_release,
};

static int __init proc_cmdline_init(void)
{
	proc_create("cmdline", 0, NULL, &cmdline_proc_fops);
	return 0;
}
fs_initcall(proc_cmdline_init);
CEOF

    # 3. security/selinux/avc.c: 4.9 has CONFIG_SECURITY_SELINUX_TRAP between classmap.h and AVC_CACHE_SLOTS
    python3 - "$K/security/selinux/avc.c" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = '#include "classmap.h"\n#ifdef CONFIG_SECURITY_SELINUX_TRAP\n#include "trap.h"\nconst int secclass_map_size = ARRAY_SIZE(secclass_map);\n#endif\n\n#define AVC_CACHE_SLOTS\t\t\t1024\n#define AVC_DEF_CACHE_THRESHOLD\t\t2048\n#define AVC_CACHE_RECLAIM\t\t16'
new = '#include "classmap.h"\n\n#define AVC_CACHE_SLOTS\t\t\t512\n#define AVC_DEF_CACHE_THRESHOLD\t\t512\n#define AVC_CACHE_RECLAIM\t\t16\n\n#ifdef CONFIG_SECURITY_SELINUX_TRAP\n#include "trap.h"\nconst int secclass_map_size = ARRAY_SIZE(secclass_map);\n#endif'
if old in s:
    s = s.replace(old, new, 1)
open(p, "w", encoding="utf-8").write(s)
PYEOF

    SUSFS_PATCH="$SUSFS_KP/50_add_susfs_in_kernel-4.9.patch"
    SUSFS_PATCH_49="$(mktemp)"
    trap 'rm -f "$SUSFS_PATCH_49"' EXIT
    python3 - "$SUSFS_PATCH" "$SUSFS_PATCH_49" <<'PYEOF'
import sys
inp, outp = sys.argv[1], sys.argv[2]
text = open(inp, encoding="utf-8").read()
parts = text.split("diff --git ")
kept = [parts[0]] + [
    "diff --git " + p
    for p in parts[1:]
    if not p.startswith("a/fs/proc/cmdline.c")
]
open(outp, "w", encoding="utf-8").write("".join(kept))
PYEOF
    if [[ -f "$SUSFS_PATCH" ]]; then
        log "Applying ${SUSFS_PATCH} (4.9.227 adapted)..."
        set +e
        (cd "$K" && patch -p1 --forward --batch --no-backup-if-mismatch < "$SUSFS_PATCH_49")
        PATCH_RC=$?
        set -e
        find "$K" \( -name '*.orig' -o -name '*.rej' \) -print -delete 2>/dev/null || true
        if (( PATCH_RC != 0 )) || ! grep -qF 'susfs.o' "$K/fs/Makefile" 2>/dev/null; then
            die "SUSFS patch failed (rc=${PATCH_RC})."
        fi
    fi
fi

# CRITICAL FIX 4.9.227: Insert getname_flags declaration into fs/internal.h
python3 - "$K/fs/internal.h" <<'PYEOF'
import sys
path = sys.argv[1]
decl = "extern struct filename *getname_flags(const char __user *filename, int flags, int *empty);\n"
with open(path, "r", encoding="utf-8") as f:
    content = f.read()
if "getname_flags" not in content:
    lines = content.splitlines(keepends=True)
    for i, line in enumerate(lines):
        if "extern int filename_lookup" in line:
            insert_idx = i
            break
    if insert_idx is None:
        for i, line in enumerate(lines):
            if "vfs_path_lookup" in line:
                insert_idx = i + 1
                break
    if insert_idx is not None:
        lines.insert(insert_idx, decl)
    else:
        lines.append("\n" + decl)
    with open(path, "w", encoding="utf-8") as f:
        f.writelines(lines)
PYEOF

python3 - "$K/KernelSU/kernel/supercall/dispatch.c" <<'PYEOF_DISP'
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = t.replace(
    "    case CMD_SUSFS_SET_SUS_PATH_UID_FILTER: {",
    "#if 0 /* 4.9 v2.3.0: no susfs_set_sus_path_uid_filter yet */\n    case CMD_SUSFS_SET_SUS_PATH_UID_FILTER: {",
    1,
)
t = t.replace(
    "    case CMD_SUSFS_SET_PRIORITY_UID_FILTER: {",
    "#if 0 /* 4.9 v2.3.0: no susfs_set_priority_uid_filter yet */\n    case CMD_SUSFS_SET_PRIORITY_UID_FILTER: {",
    1,
)
# close each guarded case: find 'susfs_set_..._uid_filter(arg);' then the next '    }' line, insert #endif
lines = t.splitlines(keepends=True)
for marker in ("CMD_SUSFS_SET_SUS_PATH_UID_FILTER", "CMD_SUSFS_SET_PRIORITY_UID_FILTER"):
    for i, line in enumerate(lines):
        if marker in line and "case" in line:
            for j in range(i, len(lines)):
                if lines[j].strip() == "}":
                    lines.insert(j + 1, "#endif /* 4.9 v2.3.0 compat */\n")
                    break
            break
t = "".join(lines)
open(p, "w", encoding="utf-8").write(t)
PYEOF_DISP

# BakaSU main calls 5 SUSFS funcs missing from 4.9 v2.3.0 port; provide no-op stubs (single TU)
python3 - "$K/KernelSU/kernel/manager/throne_tracker.c" "$K/KernelSU/kernel/selinux/sepolicy.c" <<'PYEOF_STUB'
import sys
decls = """/* SUSFS 4.9 v2.3.0 compat stubs: 4.9 port predates UID-filter/AVD features */
void susfs_parse_priority_app_strings(void);
void susfs_parse_sus_path_app_strings(void);
int susfs_add_sus_avd_allowed_by_type(unsigned int s, unsigned int t, unsigned int c, unsigned int a);
"""
defs = """
void susfs_parse_priority_app_strings(void) {}
void susfs_parse_sus_path_app_strings(void) {}
int susfs_add_sus_avd_allowed_by_type(unsigned int s, unsigned int t, unsigned int c, unsigned int a) { (void)s; (void)t; (void)c; (void)a; return 0; }
"""
for idx, path in enumerate(sys.argv[1:]):
    t = open(path, encoding="utf-8").read()
    if "SUSFS 4.9 v2.3.0 compat stubs" not in t:
        lines = t.splitlines(keepends=True)
        li = max((i for i, l in enumerate(lines[:80]) if l.startswith("#include")), default=-1)
        lines.insert(li + 1, decls)
        t = "".join(lines)
        if idx == 0:
            t += defs
        open(path, "w", encoding="utf-8").write(t)
PYEOF_STUB

# ---------------------------------------------------------------------------
# Step 2: Re:Kernel (Sakion-Team/Re-Kernel adapted for 4.9.227)
# ---------------------------------------------------------------------------
log "Step 2: Applying Re:Kernel (4.9.227 adaptation)..."

if [[ -d "$PATCH_DIR/Re-Kernel/Integrate/rekernel" && ! -f "$K/include/linux/rekernel.h" ]]; then
    cp -f "$PATCH_DIR/Re-Kernel/Integrate/rekernel/"* "$K/include/linux/" 2>/dev/null || true
fi

cat > "$K/include/linux/rekernel.h" <<'EOF'
/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Re:Kernel header for Linux 4.9.227
 */
#ifndef _REKERNEL_H
#define _REKERNEL_H

#include <linux/init.h>
#include <linux/types.h>
#include <linux/sched.h>
#include <linux/freezer.h>

#define NETLINK_REKERNEL_MAX     		26
#define NETLINK_REKERNEL_MIN     		22
#define USER_PORT        			100
#define PACKET_SIZE 				128
#define MIN_USERAPP_UID 			(10000)
#define MAX_SYSTEM_UID  			(2000)
#define RESERVE_ORDER				17
#define WARN_AHEAD_SPACE			(1 << RESERVE_ORDER)

static inline bool line_is_frozen(struct task_struct *task)
{
	if (!task || !task->group_leader)
		return false;
	return frozen(task->group_leader) || freezing(task->group_leader);
}

int start_rekernel_server(void);
int send_netlink_message(char *msg, uint16_t len);

#endif /* _REKERNEL_H */
EOF

mkdir -p "$K/drivers/rekernel"
cat > "$K/drivers/rekernel/rekernel.c" <<'EOF'
// SPDX-License-Identifier: GPL-2.0
/*
 * Re:Kernel netlink server implementation for Linux 4.9.227
 */
#include <linux/init.h>
#include <linux/types.h>
#include <linux/kernel.h>
#include <linux/string.h>
#include <linux/seq_file.h>
#include <linux/proc_fs.h>
#include <net/sock.h>
#include <linux/netlink.h>
#include <linux/rekernel.h>

static struct sock *rekernel_netlink = NULL;
extern struct net init_net;
static int netlink_unit = NETLINK_REKERNEL_MIN;

int send_netlink_message(char *msg, uint16_t len)
{
	struct sk_buff *skbuffer;
	struct nlmsghdr *nlhdr;

	skbuffer = nlmsg_new(len, GFP_ATOMIC);
	if (!skbuffer) {
		printk("Re:Kernel netlink alloc failure.\n");
		return -1;
	}

	nlhdr = nlmsg_put(skbuffer, 0, 0, netlink_unit, len, 0);
	if (!nlhdr) {
		printk("Re:Kernel nlmsg_put failure.\n");
		nlmsg_free(skbuffer);
		return -1;
	}

	memcpy(nlmsg_data(nlhdr), msg, len);
	return netlink_unicast(rekernel_netlink, skbuffer, USER_PORT, MSG_DONTWAIT);
}

static void netlink_rcv_msg(struct sk_buff *skbuffer)
{
	/* Ignore recv msg. */
}

static struct netlink_kernel_cfg rekernel_cfg = {
	.input = netlink_rcv_msg,
};

static int rekernel_unit_show(struct seq_file *m, void *v)
{
	seq_printf(m, "%d\n", netlink_unit);
	return 0;
}

static int rekernel_unit_open(struct inode *inode, struct file *file)
{
	return single_open(file, rekernel_unit_show, NULL);
}

static const struct file_operations rekernel_unit_fops = {
	.open   = rekernel_unit_open,
	.read   = seq_read,
	.llseek = seq_lseek,
	.release = single_release,
	.owner  = THIS_MODULE,
};

static struct proc_dir_entry *rekernel_dir, *rekernel_unit_entry;

int start_rekernel_server(void)
{
	if (rekernel_netlink != NULL)
		return 0;

	for (netlink_unit = NETLINK_REKERNEL_MIN; netlink_unit < NETLINK_REKERNEL_MAX; netlink_unit++) {
		rekernel_netlink = (struct sock *)netlink_kernel_create(&init_net, netlink_unit, &rekernel_cfg);
		if (rekernel_netlink != NULL)
			break;
	}

	if (rekernel_netlink == NULL) {
		printk("Re:Kernel: Failed to create server!\n");
		return -1;
	}
	printk("Re:Kernel: Created server! NETLINK UNIT: %d\n", netlink_unit);

	rekernel_dir = proc_mkdir("rekernel", NULL);
	if (!rekernel_dir) {
		printk("Re:Kernel: create /proc/rekernel failed!\n");
	} else {
		char buff[32];
		snprintf(buff, sizeof(buff), "%d", netlink_unit);
		rekernel_unit_entry = proc_create(buff, 0644, rekernel_dir, &rekernel_unit_fops);
		if (!rekernel_unit_entry)
			printk("Re:Kernel: create rekernel unit failed!\n");
	}

	return 0;
}
EOF

cat > "$K/drivers/rekernel/Makefile" <<'EOF'
obj-y += rekernel.o
EOF

if ! grep -qF 'obj-y += rekernel/' "$K/drivers/Makefile" 2>/dev/null; then
    printf '\nobj-y += rekernel/\n' >> "$K/drivers/Makefile"
fi

# Patch drivers/android/binder.c for 4.9.227
python3 - "$K/drivers/android/binder.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "#include <linux/rekernel.h>" not in text:
    lines = text.splitlines(keepends=True)
    last_inc = 0
    for i, line in enumerate(lines[:60]):
        if line.startswith("#include"):
            last_inc = i + 1
    lines.insert(last_inc, "#include <linux/rekernel.h>\n")
    text = "".join(lines)

if "bindertype=reply" not in text:
    old_reply = "\t\ttarget_proc = target_thread->proc;\n"
    new_reply = (
        "\t\ttarget_proc = target_thread->proc;\n"
        "\t\tatomic_inc(&target_proc->tmp_ref);\n"
        "\t\tif (start_rekernel_server() == 0) {\n"
        "\t\t\tif (target_proc\n"
        "\t\t\t\t&& (NULL != target_proc->tsk)\n"
        "\t\t\t\t&& (NULL != proc->tsk)\n"
        "\t\t\t\t&& (task_uid(target_proc->tsk).val <= MAX_SYSTEM_UID)\n"
        "\t\t\t\t&& (proc->pid != target_proc->pid)\n"
        "\t\t\t\t&& line_is_frozen(target_proc->tsk)) {\n"
        "\t\t\t\tchar binder_kmsg[PACKET_SIZE];\n"
        "\t\t\t\tsnprintf(binder_kmsg, sizeof(binder_kmsg), \"type=Binder,bindertype=reply,oneway=0,from_pid=%d,from=%d,target_pid=%d,target=%d;\", proc->pid, task_uid(proc->tsk).val, target_proc->pid, task_uid(target_proc->tsk).val);\n"
        "\t\t\t\tsend_netlink_message(binder_kmsg, strlen(binder_kmsg));\n"
        "\t\t\t}\n"
        "\t\t}\n"
    )
    if old_reply in text:
        text = text.replace(old_reply, new_reply, 1)

if "bindertype=transaction" not in text:
    old_trans = "\t\ttarget_proc = target_node->proc;\n"
    new_trans = (
        "\t\tif (start_rekernel_server() == 0) {\n"
        "\t\t\tif (target_proc\n"
        "\t\t\t\t&& (NULL != target_proc->tsk)\n"
        "\t\t\t\t&& (NULL != proc->tsk)\n"
        "\t\t\t\t&& (task_uid(target_proc->tsk).val > MIN_USERAPP_UID)\n"
        "\t\t\t\t&& (proc->pid != target_proc->pid)\n"
        "\t\t\t\t&& line_is_frozen(target_proc->tsk)) {\n"
        "\t\t\t\tchar binder_kmsg[PACKET_SIZE];\n"
        "\t\t\t\tsnprintf(binder_kmsg, sizeof(binder_kmsg), \"type=Binder,bindertype=transaction,oneway=%d,from_pid=%d,from=%d,target_pid=%d,target=%d;\", tr->flags & TF_ONE_WAY, proc->pid, task_uid(proc->tsk).val, target_proc->pid, task_uid(target_proc->tsk).val);\n"
        "\t\t\t\tsend_netlink_message(binder_kmsg, strlen(binder_kmsg));\n"
        "\t\t\t}\n"
        "\t\t}\n"
        "\t\ttarget_proc = target_node->proc;\n"
    )
    if old_trans in text:
        text = text.replace(old_trans, new_trans, 1)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

# Patch drivers/android/binder_alloc.c for 4.9.227
python3 - "$K/drivers/android/binder_alloc.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "#include <linux/rekernel.h>" not in text:
    lines = text.splitlines(keepends=True)
    last_inc = 0
    for i, line in enumerate(lines[:60]):
        if line.startswith("#include"):
            last_inc = i + 1
    lines.insert(last_inc, "#include <linux/rekernel.h>\n")
    text = "".join(lines)

if "struct task_struct *proc_task = NULL;" not in text:
    marker = "static struct binder_buffer *binder_alloc_new_buf_locked("
    idx = text.find(marker)
    if idx != -1:
        brace = text.find("{", idx)
        if brace != -1:
            insert_at = text.find("\n", brace) + 1
            text = text[:insert_at] + "\tstruct task_struct *proc_task = NULL;\n" + text[insert_at:]

if "bindertype=free_buffer_full" not in text:
    anchor = "\tif (is_async &&\n\t    alloc->free_async_space < size + sizeof(struct binder_buffer)) {"
    hook = (
        "\tif (is_async\n"
        "\t\t&& (alloc->free_async_space < 3 * (size + sizeof(struct binder_buffer))\n"
        "\t\t|| (alloc->free_async_space < WARN_AHEAD_SPACE))) {\n"
        "\t\trcu_read_lock();\n"
        "\t\tproc_task = find_task_by_vpid(alloc->pid);\n"
        "\t\trcu_read_unlock();\n"
        "\t\tif (proc_task != NULL && start_rekernel_server() == 0) {\n"
        "\t\t\tif (line_is_frozen(proc_task)) {\n"
        "\t\t\t\tchar binder_kmsg[PACKET_SIZE];\n"
        "\t\t\t\tsnprintf(binder_kmsg, sizeof(binder_kmsg), \"type=Binder,bindertype=free_buffer_full,oneway=1,from_pid=%d,from=%d,target_pid=%d,target=%d;\", current->pid, task_uid(current).val, proc_task->pid, task_uid(proc_task).val);\n"
        "\t\t\t\tsend_netlink_message(binder_kmsg, strlen(binder_kmsg));\n"
        "\t\t\t}\n"
        "\t\t}\n"
        "\t}\n"
    )
    if anchor in text:
        text = text.replace(anchor, hook + anchor, 1)
    else:
        simple_anchor = "\tif (is_async &&\n\t    alloc->free_async_space < size"
        idx = text.find(simple_anchor)
        if idx != -1:
            text = text[:idx] + hook + text[idx:]

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

# Patch kernel/signal.c for 4.9.227
python3 - "$K/kernel/signal.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "#include <linux/rekernel.h>" not in text:
    lines = text.splitlines(keepends=True)
    last_inc = 0
    for i, line in enumerate(lines[:60]):
        if line.startswith("#include"):
            last_inc = i + 1
    lines.insert(last_inc, "#include <linux/rekernel.h>\n")
    text = "".join(lines)

if "type=Signal" not in text:
    sig_hook = (
        "\tif (start_rekernel_server() == 0) {\n"
        "\t\tif (line_is_frozen(current) && (sig == SIGKILL || sig == SIGTERM || sig == SIGABRT || sig == SIGQUIT)) {\n"
        "\t\t\tchar binder_kmsg[PACKET_SIZE];\n"
        "\t\t\tsnprintf(binder_kmsg, sizeof(binder_kmsg), \"type=Signal,signal=%d,killer_pid=%d,killer=%d,dst_pid=%d,dst=%d;\", sig, task_tgid_nr(p), task_uid(p).val, task_tgid_nr(current), task_uid(current).val);\n"
        "\t\t\tsend_netlink_message(binder_kmsg, strlen(binder_kmsg));\n"
        "\t\t}\n"
        "\t}\n"
    )
    marker = "int do_send_sig_info(int sig, struct siginfo *info, struct task_struct *p,\n\t\t\tbool group)\n{"
    idx = text.find(marker)
    if idx != -1:
        brace = text.find("{", idx)
        insert_at = text.find("\n", brace) + 1
        text = text[:insert_at] + sig_hook + text[insert_at:]

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

# ---------------------------------------------------------------------------
# Step 3: le9uo (firelzrd/le9uo adapted for 4.9.227)
# ---------------------------------------------------------------------------
log "Step 3: Applying le9uo (4.9.227 adaptation)..."

python3 - "$K/include/linux/mm.h" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "sysctl_workingset_protection" not in text:
    block = (
        "extern bool sysctl_workingset_protection;\n"
        "extern u8 sysctl_anon_min_ratio;\n"
        "extern u8 sysctl_clean_low_ratio;\n"
        "extern u8 sysctl_clean_min_ratio;\n"
        "int vm_workingset_protection_update_handler(const struct ctl_table *table, int write, void __user *buffer, size_t *lenp, loff_t *ppos);\n\n"
    )
    anchor = "extern unsigned long sysctl_user_reserve_kbytes;"
    if anchor in text:
        text = text.replace(anchor, block + anchor, 1)
    else:
        text = text + "\n" + block

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

python3 - "$K/mm/Kconfig" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "config ANON_MIN_RATIO" not in text:
    block = (
        "config ANON_MIN_RATIO\n"
        "\tint \"Default value for vm.anon_min_ratio\"\n"
        "\tdepends on SYSCTL\n"
        "\trange 0 100\n"
        "\tdefault 15\n"
        "\thelp\n"
        "\t  This option sets the default value for vm.anon_min_ratio sysctl knob.\n"
        "\n"
        "config CLEAN_LOW_RATIO\n"
        "\tint \"Default value for vm.clean_low_ratio\"\n"
        "\tdepends on SYSCTL\n"
        "\trange 0 100\n"
        "\tdefault 0\n"
        "\thelp\n"
        "\t  This option sets the default value for vm.clean_low_ratio sysctl knob.\n"
        "\n"
        "config CLEAN_MIN_RATIO\n"
        "\tint \"Default value for vm.clean_min_ratio\"\n"
        "\tdepends on SYSCTL\n"
        "\trange 0 100\n"
        "\tdefault 15\n"
        "\thelp\n"
        "\t  This option sets the default value for vm.clean_min_ratio sysctl knob.\n\n"
    )
    text = text.rstrip("\n") + "\n\n" + block

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

python3 - "$K/mm/mm_init.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "le9" not in text:
    msg = '\tprintk(KERN_INFO "le9 Unofficial (le9uo) working set protection (4.9.227) by Masahito Suzuki (forked from hakavlad\'s original le9 patch)\\n");\n'
    marker = "static void __init mem_init_print_info(void)"
    idx = text.find(marker)
    if idx == -1:
        marker = "static void __init mem_init(void)"
        idx = text.find(marker)
    if idx != -1:
        brace = text.find("{", idx)
        close_brace = text.find("\n}", brace)
        if close_brace != -1:
            text = text[:close_brace + 1] + msg + text[close_brace + 1:]

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

python3 - "$K/mm/util.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "workingset_protection" not in text:
    entries = (
        "\t{\n"
        "\t\t.procname\t= \"workingset_protection\",\n"
        "\t\t.data\t\t= &sysctl_workingset_protection,\n"
        "\t\t.maxlen\t\t= sizeof(bool),\n"
        "\t\t.mode\t\t= 0644,\n"
        "\t\t.proc_handler\t= proc_dointvec_minmax,\n"
        "\t\t.extra1\t\t= SYSCTL_ZERO,\n"
        "\t\t.extra2\t\t= SYSCTL_ONE,\n"
        "\t},\n"
        "\t{\n"
        "\t\t.procname\t= \"anon_min_ratio\",\n"
        "\t\t.data\t\t= &sysctl_anon_min_ratio,\n"
        "\t\t.maxlen\t\t= sizeof(u8),\n"
        "\t\t.mode\t\t= 0644,\n"
        "\t\t.proc_handler\t= vm_workingset_protection_update_handler,\n"
        "\t\t.extra1\t\t= SYSCTL_ZERO,\n"
        "\t\t.extra2\t\t= SYSCTL_ONE_HUNDRED,\n"
        "\t},\n"
        "\t{\n"
        "\t\t.procname\t= \"clean_low_ratio\",\n"
        "\t\t.data\t\t= &sysctl_clean_low_ratio,\n"
        "\t\t.maxlen\t\t= sizeof(u8),\n"
        "\t\t.mode\t\t= 0644,\n"
        "\t\t.proc_handler\t= vm_workingset_protection_update_handler,\n"
        "\t\t.extra1\t\t= SYSCTL_ZERO,\n"
        "\t\t.extra2\t\t= SYSCTL_ONE_HUNDRED,\n"
        "\t},\n"
        "\t{\n"
        "\t\t.procname\t= \"clean_min_ratio\",\n"
        "\t\t.data\t\t= &sysctl_clean_min_ratio,\n"
        "\t\t.maxlen\t\t= sizeof(u8),\n"
        "\t\t.mode\t\t= 0644,\n"
        "\t\t.proc_handler\t= vm_workingset_protection_update_handler,\n"
        "\t\t.extra1\t\t= SYSCTL_ZERO,\n"
        "\t\t.extra2\t\t= SYSCTL_ONE_HUNDRED,\n"
        "\t},\n"
    )
    marker = "static const struct ctl_table util_sysctl_table[] = {"
    idx = text.find(marker)
    if idx != -1:
        brace = text.find("{", idx)
        close_brace = text.find("\n};", brace)
        if close_brace != -1:
            text = text[:close_brace + 1] + entries + text[close_brace + 1:]

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

python3 - "$K/mm/vmscan.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

# 1. Add fields to struct scan_control
if "anon_below_min" not in text:
    marker = "struct scan_control {"
    idx = text.find(marker)
    if idx != -1:
        brace = text.find("{", idx)
        insert_at = text.find("\n", brace) + 1
        fields = (
            "\t/* Working set protection (le9uo) */\n"
            "\tunsigned int anon_below_min:1;\n"
            "\tunsigned int clean_below_low:1;\n"
            "\tunsigned int clean_below_min:1;\n\n"
        )
        text = text[:insert_at] + fields + text[insert_at:]

# 2. Add global sysctl variables and helpers after struct scan_control
if "bool sysctl_workingset_protection" not in text:
    marker = "bool sysctl_workingset_protection"
    if marker not in text:
        anchor = "/*\n * From 0 .. MAX_SWAPPINESS"
        if anchor not in text:
            anchor = "unsigned long vm_total_pages;"
        if anchor in text:
            gvars = (
                "#ifndef page_is_file_lru\n"
                "#define page_is_file_lru(page) page_is_file_cache(page)\n"
                "#endif\n\n"
                "bool sysctl_workingset_protection __read_mostly = true;\n"
                "u8 sysctl_anon_min_ratio __read_mostly = CONFIG_ANON_MIN_RATIO;\n"
                "u8 sysctl_clean_low_ratio __read_mostly = CONFIG_CLEAN_LOW_RATIO;\n"
                "u8 sysctl_clean_min_ratio __read_mostly = CONFIG_CLEAN_MIN_RATIO;\n"
                "static unsigned long sysctl_anon_min_ratio_kb __read_mostly = 0;\n"
                "static unsigned long sysctl_clean_low_ratio_kb __read_mostly = 0;\n"
                "static unsigned long sysctl_clean_min_ratio_kb __read_mostly = 0;\n"
                "static unsigned long workingset_protection_prev_totalram __read_mostly = 0;\n\n"
            )
            text = text.replace(anchor, gvars + anchor, 1)

# 3. Add helper and handler before shrink_node_memcgs / shrink_node
if "prepare_workingset_protection" not in text:
    helpers = (
        "int vm_workingset_protection_update_handler(const struct ctl_table *table, int write,\n"
        "\t\t\t\t\t\t\t    void __user *buffer, size_t *lenp, loff_t *ppos)\n"
        "{\n"
        "\tint val;\n"
        "\tint ret;\n"
        "\tstruct ctl_table tmp = *table;\n"
        "\n"
        "\ttmp.data = &val;\n"
        "\ttmp.maxlen = sizeof(val);\n"
        "\tval = *(u8 *)table->data;\n"
        "\tret = proc_dointvec_minmax(&tmp, write, buffer, lenp, ppos);\n"
        "\tif (ret || !write)\n"
        "\t\treturn ret;\n"
        "\t*(u8 *)table->data = (u8)val;\n"
        "\treturn 0;\n"
        "}\n\n"
        "static void prepare_workingset_protection(pg_data_t *pgdat, struct scan_control *sc)\n"
        "{\n"
        "\tunsigned long node_mem_total;\n"
        "\tstruct sysinfo i;\n"
        "\n"
        "\tif (!sysctl_workingset_protection) {\n"
        "\t\tsc->anon_below_min = 0;\n"
        "\t\tsc->clean_below_low = 0;\n"
        "\t\tsc->clean_below_min = 0;\n"
        "\t\treturn;\n"
        "\t}\n"
        "\n"
        "\tif (sysctl_anon_min_ratio || sysctl_clean_low_ratio || sysctl_clean_min_ratio) {\n"
        "\t\tsi_meminfo(&i);\n"
        "\t\tnode_mem_total = (unsigned long)i.totalram;\n"
        "\n"
        "\t\tif (workingset_protection_prev_totalram != node_mem_total) {\n"
        "\t\t\tsysctl_anon_min_ratio_kb =\n"
        "\t\t\t\tnode_mem_total * sysctl_anon_min_ratio / 100;\n"
        "\t\t\tsysctl_clean_low_ratio_kb =\n"
        "\t\t\t\tnode_mem_total * sysctl_clean_low_ratio / 100;\n"
        "\t\t\tsysctl_clean_min_ratio_kb =\n"
        "\t\t\t\tnode_mem_total * sysctl_clean_min_ratio / 100;\n"
        "\t\t\tworkingset_protection_prev_totalram = node_mem_total;\n"
        "\t\t}\n"
        "\t}\n"
        "\n"
        "\tif (sysctl_anon_min_ratio) {\n"
        "\t\tunsigned long reclaimable_anon =\n"
        "\t\t\tnode_page_state(pgdat, NR_ACTIVE_ANON) +\n"
        "\t\t\tnode_page_state(pgdat, NR_INACTIVE_ANON) +\n"
        "\t\t\tnode_page_state(pgdat, NR_ISOLATED_ANON);\n"
        "\t\tsc->anon_below_min = reclaimable_anon < sysctl_anon_min_ratio_kb;\n"
        "\t} else {\n"
        "\t\tsc->anon_below_min = 0;\n"
        "\t}\n"
        "\n"
        "\tif (sysctl_clean_low_ratio || sysctl_clean_min_ratio) {\n"
        "\t\tunsigned long reclaimable_file, dirty, clean;\n"
        "\n"
        "\t\treclaimable_file =\n"
        "\t\t\tnode_page_state(pgdat, NR_ACTIVE_FILE) +\n"
        "\t\t\tnode_page_state(pgdat, NR_INACTIVE_FILE) +\n"
        "\t\t\tnode_page_state(pgdat, NR_ISOLATED_FILE);\n"
        "\t\tdirty = node_page_state(pgdat, NR_FILE_DIRTY);\n"
        "\t\tif (reclaimable_file > dirty)\n"
        "\t\t\tclean = reclaimable_file - dirty;\n"
        "\t\telse\n"
        "\t\t\tclean = 0;\n"
        "\n"
        "\t\tsc->clean_below_low = clean < sysctl_clean_low_ratio_kb;\n"
        "\t\tsc->clean_below_min = clean < sysctl_clean_min_ratio_kb;\n"
        "\t} else {\n"
        "\t\tsc->clean_below_low = 0;\n"
        "\t\tsc->clean_below_min = 0;\n"
        "\t}\n"
        "}\n\n"
    )
    anchor = "static bool shrink_node(pg_data_t *pgdat, struct scan_control *sc)"
    if anchor in text:
        text = text.replace(anchor, helpers + anchor, 1)

# 4. In shrink_page_list, after may_unmap && page_mapped check
if "page_is_file_lru(page) ? sc->clean_below_min" not in text:
    anchor = "\tif (!sc->may_unmap && page_mapped(page))\n\t\tgoto keep_locked;\n"
    hook = (
        "\n\t\tif (page_is_file_lru(page) ? sc->clean_below_min :\n"
        "\t\t\t\t(sc->anon_below_min && !sc->clean_below_min))\n"
        "\t\t\tgoto keep_locked;\n"
    )
    if anchor in text:
        text = text.replace(anchor, anchor + hook, 1)

# 5. In get_scan_count, add clean_below_low || clean_below_min early goto and scan = 0
gsc_idx = text.find("static void get_scan_count(")
gsc_slice = text[gsc_idx:] if gsc_idx != -1 else ""
if "sc->clean_below_low || sc->clean_below_min" not in gsc_slice:
    anchor = "\tif (!IS_ENABLED(CONFIG_BALANCE_ANON_FILE_RECLAIM) &&\n\t    !inactive_list_is_low(lruvec, true, sc) &&"
    early = (
        "\t/*\n"
        "\t * Force-scan anon if clean file pages is under vm.clean_low_ratio\n"
        "\t * or vm.clean_min_ratio.\n"
        "\t */\n"
        "\tif (sc->clean_below_low || sc->clean_below_min) {\n"
        "\t\tscan_balance = SCAN_ANON;\n"
        "\t\tgoto out;\n"
        "\t}\n\n"
    )
    if anchor in text:
        text = text.replace(anchor, early + anchor, 1)

gsc_slice = text[text.find("static void get_scan_count("):] if "static void get_scan_count(" in text else ""
if "file ? sc->clean_below_min : sc->anon_below_min" not in gsc_slice:
    anchor = "\t\t*lru_pages += size;\n\t\tnr[lru] = scan;"
    repl = (
        "\t\t\tif (file ? sc->clean_below_min : sc->anon_below_min)\n"
        "\t\t\t\tscan = 0;\n\n"
        "\t\t\t*lru_pages += size;\n\t\t\tnr[lru] = scan;"
    )
    if anchor in text:
        text = text.replace(anchor, repl, 1)
    else:
        anchor2 = "\t\tnr[lru] = scan;"
        if anchor2 in text:
            text = text.replace(
                anchor2,
                "\t\tif (file ? sc->clean_below_min : sc->anon_below_min)\n\t\t\tscan = 0;\n" + anchor2,
                1,
            )

# 6. Call prepare_workingset_protection before shrink_node_memcgs
if "static void prepare_workingset_protection" in text and "prepare_workingset_protection(pgdat, sc);" not in text.split("static void prepare_workingset_protection")[1]:
    for anchor in ("\t\t\tshrink_node_memcg(pgdat, memcg, sc, &lru_pages);", "\tshrink_node_memcgs(pgdat, sc);"):
        if anchor in text:
            indent = anchor[:len(anchor) - len(anchor.lstrip("\t"))]
            text = text.replace(anchor, f"{indent}prepare_workingset_protection(pgdat, sc);\n\n{anchor}", 1)
            break

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

# ---------------------------------------------------------------------------
# Step 4: LZ4KDR (firelzrd/zram-ir adapted for 4.9.227)
# ---------------------------------------------------------------------------
log "Step 4: Applying LZ4KDR (4.9.227 crypto_comp + zram adaptation)..."

LZ4KDR_PATCH="${PATCH_DIR}/zram-ir/patches/0001-6.12.74-lz4kdr-v1.5.patch"
if [[ ! -f "$LZ4KDR_PATCH" ]]; then
    LZ4KDR_PATCH="$(find "$PATCH_DIR/zram-ir" -maxdepth 3 -name '*lz4kdr*.patch' 2>/dev/null | head -n 1 || true)"
fi

if [[ -n "$LZ4KDR_PATCH" && -f "$LZ4KDR_PATCH" ]]; then
    python3 - "$K" "$LZ4KDR_PATCH" <<'PYEOF'
import os
import sys

k_dir = sys.argv[1]
patch_path = sys.argv[2]

with open(patch_path, "r", encoding="utf-8") as f:
    lines = f.readlines()

cur_file = None
buf = []
in_hunk = False
files_written = set()

def flush(target_root, rel_path, content_lines):
    if not rel_path or not (rel_path.startswith("lib/lz4kdr/") or rel_path == "include/linux/lz4kdr.h"):
        return
    out_path = os.path.join(target_root, rel_path)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as out:
        out.writelines(content_lines)
    files_written.add(rel_path)

for line in lines:
    if line.startswith("diff --git "):
        flush(k_dir, cur_file, buf)
        cur_file = None
        buf = []
        in_hunk = False
        parts = line.strip().split(" b/", 1)
        if len(parts) == 2:
            cur_file = parts[1]
    elif cur_file is not None:
        if line.startswith("@@"):
            in_hunk = True
        elif in_hunk:
            if line.startswith("+") and not line.startswith("+++"):
                buf.append(line[1:])
            elif line.startswith("-") or line.startswith("\\"):
                continue
            elif line.startswith(" "):
                buf.append(line[1:])

flush(k_dir, cur_file, buf)

# Ensure compatibility inline functions LZ4KDR_compress_default / LZ4KDR_decompress_safe exist in include/linux/lz4kdr.h
hdr = os.path.join(k_dir, "include/linux/lz4kdr.h")
if os.path.isfile(hdr):
    with open(hdr, "r", encoding="utf-8") as f:
        htext = f.read()
    if "LZ4KDR_compress_default" not in htext:
        compat = (
            "\nstatic inline int LZ4KDR_compress_default(const char *src, char *dst, int srcSize, int dstCapacity, char *ht)\n"
            "{\n"
            "\treturn lz4kdr_encode(ht, src, dst, (unsigned)srcSize, (unsigned)dstCapacity, 0);\n"
            "}\n\n"
            "static inline int LZ4KDR_decompress_safe(const char *src, char *dst, int compressedSize, int dstCapacity)\n"
            "{\n"
            "\treturn lz4kdr_decode(src, dst, (unsigned)compressedSize, (unsigned)dstCapacity);\n"
            "}\n\n"
        )
        htext = htext.replace("#endif /* _LZ4KDR_H */", compat + "#endif /* _LZ4KDR_H */")
        with open(hdr, "w", encoding="utf-8") as f:
            f.write(htext)
PYEOF

    mkdir -p "$K/lib/lz4kdr"
    cat > "$K/lib/lz4kdr/Makefile" <<'EOF'
# SPDX-License-Identifier: GPL-2.0
obj-$(CONFIG_LZ4KDR) += lz4kdr_encode.o lz4kdr_decode.o
EOF
else
    warn "LZ4KDR patch not found under ${PATCH_DIR}/zram-ir; creating fallback stubs."
    mkdir -p "$K/lib/lz4kdr" "$K/include/linux"
fi

if [[ ! -f "$K/include/linux/lz4kdr.h" ]]; then
    cat > "$K/include/linux/lz4kdr.h" <<'EOF'
/* SPDX-License-Identifier: Dual BSD/GPL */
#ifndef _LZ4KDR_H
#define _LZ4KDR_H

unsigned lz4kdr_encode_state_bytes_min(void);
int lz4kdr_encode(void *const state, const void *const in, void *out,
                  unsigned in_max, unsigned out_max, unsigned out_limit);
int lz4kdr_decode(const void *const in, void *const out,
                  unsigned in_max, unsigned out_max);

static inline int LZ4KDR_compress_default(const char *src, char *dst, int srcSize, int dstCapacity, char *ht)
{
    return lz4kdr_encode(ht, src, dst, (unsigned)srcSize, (unsigned)dstCapacity, 0);
}

static inline int LZ4KDR_decompress_safe(const char *src, char *dst, int compressedSize, int dstCapacity)
{
    return lz4kdr_decode(src, dst, (unsigned)compressedSize, (unsigned)dstCapacity);
}

#endif /* _LZ4KDR_H */
EOF
fi

if ! grep -qF 'obj-$(CONFIG_LZ4KDR) += lz4kdr/' "$K/lib/Makefile" 2>/dev/null; then
    printf 'obj-$(CONFIG_LZ4KDR) += lz4kdr/\n' >> "$K/lib/Makefile"
fi

python3 - "$K/lib/Kconfig" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "config LZ4KDR" not in text:
    block = (
        "config LZ4KDR\n"
        "\ttristate \"LZ4KDR codec\"\n"
        "\tdefault y\n"
        "\n"
        "config LZ4KDR_COMPRESS\n"
        "\ttristate\n"
        "\n"
        "config LZ4KDR_DECOMPRESS\n"
        "\ttristate\n\n"
    )
    anchor = "config LZ4HC_COMPRESS"
    if anchor in text:
        text = text.replace(anchor, block + anchor, 1)
    else:
        text = text.rstrip("\n") + "\n\n" + block

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

cat > "$K/crypto/lz4kdr.c" <<'EOF'
// SPDX-License-Identifier: GPL-2.0-only
/*
 * Cryptographic API: LZ4KDR compressor/decompressor wrapper (4.9 crypto_comp API)
 */
#include <linux/init.h>
#include <linux/module.h>
#include <linux/crypto.h>
#include <linux/vmalloc.h>
#include <linux/lz4kdr.h>

struct lz4kdr_ctx {
	void *ht;
};

static int lz4kdr_init(struct crypto_tfm *tfm)
{
	struct lz4kdr_ctx *ctx = crypto_tfm_ctx(tfm);

	ctx->ht = vmalloc(lz4kdr_encode_state_bytes_min());
	if (!ctx->ht)
		return -ENOMEM;

	return 0;
}

static void lz4kdr_exit(struct crypto_tfm *tfm)
{
	struct lz4kdr_ctx *ctx = crypto_tfm_ctx(tfm);

	vfree(ctx->ht);
}

static int lz4kdr_compress(struct crypto_tfm *tfm, const u8 *src,
			   unsigned int slen, u8 *dst, unsigned int *dlen)
{
	struct lz4kdr_ctx *ctx = crypto_tfm_ctx(tfm);
	int err;

	err = LZ4KDR_compress_default(src, dst, slen, *dlen, ctx->ht);
	if (err < 0)
		return -EINVAL;

	*dlen = err;
	return 0;
}

static int lz4kdr_decompress(struct crypto_tfm *tfm, const u8 *src,
			     unsigned int slen, u8 *dst, unsigned int *dlen)
{
	int err;

	err = LZ4KDR_decompress_safe(src, dst, slen, *dlen);
	if (err < 0)
		return -EINVAL;

	*dlen = err;
	return 0;
}

static struct crypto_alg alg_lz4kdr = {
	.cra_name		= "lz4kdr",
	.cra_flags		= CRYPTO_ALG_TYPE_COMPRESS,
	.cra_ctxsize		= sizeof(struct lz4kdr_ctx),
	.cra_module		= THIS_MODULE,
	.cra_list		= LIST_HEAD_INIT(alg_lz4kdr.cra_list),
	.cra_init		= lz4kdr_init,
	.cra_exit		= lz4kdr_exit,
	.cra_u			= { .compress = {
	.coa_compress		= lz4kdr_compress,
	.coa_decompress		= lz4kdr_decompress } }
};

static int __init lz4kdr_mod_init(void)
{
	return crypto_register_alg(&alg_lz4kdr);
}

static void __exit lz4kdr_mod_fini(void)
{
	crypto_unregister_alg(&alg_lz4kdr);
}

module_init(lz4kdr_mod_init);
module_exit(lz4kdr_mod_fini);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("LZ4KDR Compression Algorithm");
MODULE_ALIAS_CRYPTO("lz4kdr");
EOF

if ! grep -qF 'obj-$(CONFIG_LZ4KDR) += lz4kdr.o' "$K/crypto/Makefile" 2>/dev/null; then
    printf 'obj-$(CONFIG_LZ4KDR) += lz4kdr.o\n' >> "$K/crypto/Makefile"
fi

python3 - "$K/crypto/Kconfig" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if "config CRYPTO_LZ4KDR" not in text:
    block = (
        "config CRYPTO_LZ4KDR\n"
        "\ttristate \"LZ4KDR compression algorithm\"\n"
        "\tdepends on CRYPTO\n"
        "\tselect LZ4KDR\n"
        "\tdefault y\n"
        "\thelp\n"
        "\t  This is the LZ4KDR compression algorithm for zram.\n\n"
    )
    anchor = "config CRYPTO_LZ4HC"
    if anchor in text:
        text = text.replace(anchor, block + anchor, 1)
    else:
        text = text.rstrip("\n") + "\n\n" + block

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

python3 - "$K/drivers/block/zram/zcomp.c" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

if '"lz4kdr"' not in text:
    entry = (
        "#if defined(CONFIG_LZ4KDR) || defined(CONFIG_CRYPTO_LZ4KDR)\n"
        "\t\"lz4kdr\",\n"
        "#endif\n"
    )
    anchor = "\t/* add new compressors before this line */"
    if anchor in text:
        text = text.replace(anchor, entry + anchor, 1)
    elif "static const char *backends[] = {" in text:
        marker = "static const char *backends[] = {"
        idx = text.find(marker)
        brace = text.find("{", idx)
        insert_at = text.find("\n", brace) + 1
        text = text[:insert_at] + entry + text[insert_at:]
    elif "static const struct zcomp_ops *backends[] = {" in text:
        marker = "static const struct zcomp_ops *backends[] = {"
        idx = text.find(marker)
        brace = text.find("{", idx)
        insert_at = text.find("\n", brace) + 1
        ops_entry = (
            "#if IS_ENABLED(CONFIG_LZ4KDR) || IS_ENABLED(CONFIG_CRYPTO_LZ4KDR)\n"
            "\t&backend_lz4kdr,\n"
            "#endif\n"
        )
        text = text[:insert_at] + ops_entry + text[insert_at:]

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

# ---------------------------------------------------------------------------
# Step 5: Update arch/arm64/configs/tama_akatsuki_defconfig
# ---------------------------------------------------------------------------
log "Step 5: Updating ${DEFCONFIG}..."

[[ -f "$DEFCONFIG" ]] || die "Defconfig not found: ${DEFCONFIG}"

python3 - "$DEFCONFIG" <<'PYEOF'
import sys
path = sys.argv[1]
required = [
    "CONFIG_KSU=y",
    "CONFIG_KSU_SUSFS=y",
    "CONFIG_KSU_SUSFS_SUS_PATH=y",
    "CONFIG_KSU_SUSFS_SUS_MOUNT=y",
    "CONFIG_KSU_SUSFS_SUS_KSTAT=y",
    "CONFIG_KSU_SUSFS_SPOOF_UNAME=y",
    "CONFIG_KSU_SUSFS_ENABLE_LOG=y",
    "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y",
    "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y",
    "CONFIG_KSU_SUSFS_OPEN_REDIRECT=y",
    "CONFIG_KSU_SUSFS_SUS_MAP=y",
    "CONFIG_ANON_MIN_RATIO=15",
    "CONFIG_CLEAN_LOW_RATIO=0",
    "CONFIG_CLEAN_MIN_RATIO=15",
    "CONFIG_LZ4KDR=y\nCONFIG_LZ4KDR_COMPRESS=y\nCONFIG_LZ4KDR_DECOMPRESS=y",
]

with open(path, "r", encoding="utf-8") as f:
    lines = f.read().splitlines()

existing_prefixes = set()
for line in lines:
    s = line.strip()
    if s.startswith("CONFIG_") and "=" in s:
        existing_prefixes.add(s.split("=", 1)[0])

to_append = []
for item in required:
    key = item.split("=", 1)[0]
    if key not in existing_prefixes:
        to_append.append(item)

if to_append:
    with open(path, "a", encoding="utf-8") as f:
        if lines and lines[-1].strip():
            f.write("\n")
        for item in to_append:
            f.write(item + "\n")
PYEOF

cat <<EOF

[DONE] Kernel patch complete for ${K}.
  - BakaSU main-latest + SUSFS kernel-4.9-v2 + 4.9.227 getname_flags fix
  - Re:Kernel (4.9.227 binder.c, binder_alloc.c, signal.c hooks)
  - le9uo working set protection (4.9.227 shrink_page_list & shrink_node_memcgs)
  - LZ4KDR (4.9.227 crypto_comp & zcomp backend)
  - Defconfig updated: ${DEFCONFIG}
EOF