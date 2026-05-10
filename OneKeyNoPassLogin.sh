#!/bin/bash

# ===============================================
# 并发批量设置SSH免密登录 + 自动添加 known_hosts + 日志记录 + 彩色输出
# author cmocn
# ===============================================

CONCURRENT=5
job_count=0

SUCCESS_LOG="success.log"
FAIL_LOG="fail.log"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # 无色

# 清空日志文件
> "$SUCCESS_LOG"
> "$FAIL_LOG"

# 1. 检查管理服务器SSH密钥
if [ ! -f "$HOME/.ssh/id_rsa" ]; then
    echo -e "${YELLOW}未找到SSH密钥，生成新的id_rsa...${NC}"
    ssh-keygen -t rsa -b 4096 -N "" -f "$HOME/.ssh/id_rsa"
else
    echo -e "${GREEN}SSH密钥已存在，跳过生成${NC}"
fi

# 2. 检查所需命令
check_command() {
    local cmd=$1
    if ! command -v $cmd &>/dev/null; then
        echo -e "${YELLOW}$cmd 不存在，尝试安装...${NC}"
        if [ -f /etc/os-release ]; then
            . /etc/os-release
            if [[ "$ID" == "ubuntu" || "$ID_LIKE" == *"debian"* ]]; then
                sudo apt update
                sudo apt install -y $cmd sshpass
            elif [[ "$ID" == "centos" || "$ID" == "rhel" || "$ID" == "fedora" ]]; then
                if [[ "$VERSION_ID" =~ ^8|[9-9] ]]; then
                    sudo dnf install -y $cmd sshpass
                else
                    sudo yum install -y $cmd sshpass
                fi
            else
                echo -e "${RED}未知操作系统，请手动安装 $cmd 和 sshpass${NC}"
                exit 1
            fi
        else
            echo -e "${RED}无法识别操作系统，请手动安装 $cmd 和 sshpass${NC}"
            exit 1
        fi
    fi
}

check_command ssh-copy-id
check_command sshpass
check_command ssh-keyscan

# 3. 检查ips.txt
if [ ! -f ips.txt ]; then
    echo -e "${RED}未找到ips.txt文件，请创建并填写服务器IP、用户名和密码${NC}"
    exit 1
fi

# 4. 设置函数
setup_ssh() {
    local ip=$1
    local user=$2
    local pass=$3

    echo -e "${YELLOW}[$ip] 开始设置免密登录...${NC}"
    sshpass -p "$pass" ssh-copy-id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$user@$ip" &>/dev/null

    if [ $? -ne 0 ]; then
        echo -e "${RED}[$ip] 设置失败，请检查网络或用户名密码${NC}"
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] $ip $user 设置失败" >> "$FAIL_LOG"
        return 1
    fi

    # 免密登录成功，添加到 known_hosts
    ssh-keyscan -H "$ip" >> ~/.ssh/known_hosts 2>/dev/null

    # 检测是否可 sudo
    ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$user@$ip" "sudo -n true" &>/dev/null
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}[$ip] 用户 $user 可以 sudo，推荐使用此用户管理服务器${NC}"
    else
        if [ "$user" != "root" ]; then
            echo -e "${YELLOW}[$ip] 用户 $user 不可 sudo，建议考虑 root 用户或配置 sudo 权限${NC}"
        else
            echo -e "${YELLOW}[$ip] 使用 root 用户管理，注意安全风险${NC}"
        fi
    fi

    echo -e "${GREEN}[$ip] 设置成功${NC}"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $ip $user 设置成功" >> "$SUCCESS_LOG"
    return 0
}

# 5. 批量并发执行
while read -r ip user pass; do
    [[ -z "$ip" || "$ip" =~ ^# ]] && continue

    setup_ssh "$ip" "$user" "$pass" &

    ((job_count++))
    if (( job_count % CONCURRENT == 0 )); then
        wait
    fi
done < ips.txt

# 等待剩余任务完成
wait

echo -e "${GREEN}所有服务器免密登录 + known_hosts 添加完成！${NC}"
echo "成功日志：$SUCCESS_LOG"
echo "失败日志：$FAIL_LOG"
