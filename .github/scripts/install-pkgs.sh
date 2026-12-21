#!/bin/bash
# CI 补丁：安装源里已删除/只剩占位条的包时自动跳过，避免整包列表因为个别包而全部失败。
#
# 背景：openkylin nile 源里 kylin-calculator、sogou-ime-ng、cpis-base 等包已被移除，
# 但 board 脚本（config/openkylin/shells/50-*.sh）仍在安装；而且 sogou 系列的残包
# 之间还互相依赖不存在的包，所以不能只看单个包是否存在，必须按 apt 的实际报错逐轮剔除。
#
# 用法：追加到 builder 的 config/public.sh 末尾，覆盖原有的 install_pkgs。

function install_pkgs() {
    if [ $# -eq 0 ]; then
        return 0
    fi

    # 第一轮：源里没有可用版本的包直接剔除（虚拟包/被废弃的包 Candidate 为 (none)）
    _ok_pkgs=()
    for _ok_pkg in "$@"; do
        _ok_cand=$(apt-cache policy "${_ok_pkg}" 2>/dev/null | awk '/^ *Candidate:/ { print $2; exit }')
        if [ -n "${_ok_cand}" ] && [ "${_ok_cand}" != "(none)" ]; then
            _ok_pkgs+=("${_ok_pkg}")
        else
            echo " => 跳过（源中无可用版本）: ${_ok_pkg}"
        fi
    done

    # 第二轮：依赖不可满足时，按 apt 报错去掉出问题的包后重试
    _ok_round=0
    while [ ${#_ok_pkgs[@]} -gt 0 ]; do
        _ok_round=$((_ok_round + 1))
        if apt-get install -y --allow-downgrades "${_ok_pkgs[@]}" >/tmp/ok-install.log 2>&1; then
            cat /tmp/ok-install.log
            return 0
        fi
        cat /tmp/ok-install.log

        if [ ${_ok_round} -ge 30 ]; then
            echo " => 剔除次数过多，放弃"
            return 1
        fi

        _ok_bad=$(awk '
            /^E: Unable to locate package / { sub(/^E: Unable to locate package /, ""); print; exit }
            / : Depends: / { sub(/^ +/, ""); sub(/ : .*/, ""); print; exit }
        ' /tmp/ok-install.log)
        if [ -z "${_ok_bad}" ]; then
            return 1
        fi

        echo " => 跳过（依赖不可满足）: ${_ok_bad}"
        _ok_rest=()
        for _ok_pkg in "${_ok_pkgs[@]}"; do
            if [ "${_ok_pkg}" != "${_ok_bad}" ]; then
                _ok_rest+=("${_ok_pkg}")
            fi
        done
        if [ ${#_ok_rest[@]} -eq ${#_ok_pkgs[@]} ]; then
            return 1
        fi
        _ok_pkgs=("${_ok_rest[@]}")
    done

    return 0
}
