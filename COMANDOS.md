# Comandos utilizados no laboratório

Comandos do projeto em ordem de etapa. Os comuns de Linux têm só a ideia central e para que foram usados; os específicos do lab são explicados parte por parte.

**(do guia)** = estava no roteiro de estudo, sem confirmação de que foi executado.

> Nenhuma senha aparece aqui. Nunca publique a saída de comandos que mostram senhas.

`sudo` na frente de um comando = rodar como administrador. Aparece sempre que o comando mexe em serviços ou lê logs do sistema.

---

## 1. Preparar as VMs e a rede

| Comando | Para que foi usado |
|---|---|
| `ip a` | Ver os IPs das placas de rede. Assim descobri os IPs host-only (`enp0s8`) de cada VM. |
| `ping 192.168.56.102` | Testar se o Windows alcança a VM pela rede host-only. |
| `df -h` | Ver o espaço livre em disco antes e depois de expandir o volume. |
| `sudo apt update && sudo apt upgrade -y` (do guia) | Atualizar o sistema antes de instalar o Wazuh. |

**Expandir o disco (primeira VM).** O instalador do Ubuntu usou só parte dos 50 GB.

```bash
sudo lvextend -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
sudo resize2fs /dev/ubuntu-vg/ubuntu-lv
```
- `lvextend -l +100%FREE` → aumenta o volume lógico (LVM) usando todo o espaço livre.
- `/dev/ubuntu-vg/ubuntu-lv` → o volume padrão criado pelo Ubuntu.
- `resize2fs` → estica o sistema de arquivos para ocupar o volume novo. Sem ele, o espaço extra não aparece.

## 2. Instalar o servidor Wazuh

```bash
curl -sO https://packages.wazuh.com/4.14/wazuh-install.sh && sudo bash ./wazuh-install.sh -a
```
Baixa o instalador oficial sem poluir a tela, mantendo o nome original do arquivo, e instala o indexer, o manager e o dashboard na mesma VM, gerando os certificados entre eles.

**Recuperar a senha do `admin`** (usado quando precisei dela de novo):
```bash
sudo tar -O -xvf wazuh-install-files.tar wazuh-install-files/wazuh-passwords.txt
```
> A saída mostra as senhas do ambiente. Nunca publique.

Dashboard: `https://192.168.56.102` no navegador do Windows (o aviso de certificado é esperado).

## 3. Instalar o agente no alvo

Comandos gerados pelo dashboard em **Agents → Deploy new agent**:

```bash
wget https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.11-1_amd64.deb && \
sudo WAZUH_MANAGER='192.168.56.102' WAZUH_AGENT_NAME='ubuntu-alvo' dpkg -i ./wazuh-agent_4.14.11-1_amd64.deb
```
- `wget` → baixa o pacote do agente (mesma versão do servidor, 4.14.11).
- `WAZUH_MANAGER` → IP do servidor, gravado na configuração do agente.
- `WAZUH_AGENT_NAME` → nome que aparece no dashboard.
- `dpkg -i` → instala um pacote `.deb` local.

```bash
sudo systemctl daemon-reload
sudo systemctl enable wazuh-agent
sudo systemctl start wazuh-agent
```
`systemctl` controla os serviços do Linux. Aqui: recarregar a lista de serviços, fazer o agente iniciar com a VM e ligá-lo agora.

**Conferir no servidor:**
```bash
sudo /var/ossec/bin/agent_control -l
```
- `agent_control` → ferramenta do Wazuh para gerenciar agentes; `-l` lista todos.
- Esperado: `ubuntu-alvo`, ID `001`, `Active`.

## 4. Simular o ataque

**Fase manual (primeiro teste, do Windows):**

| Comando | Para que foi usado |
|---|---|
| `ssh hacker@192.168.56.103` | Tentar logar com usuário inexistente e senhas erradas, várias vezes. Cada falha vira um alerta da regra nativa 5710 (origem: o Windows 11). |

**Fase automatizada (VM atacante com Hydra):**

| Comando | Para que foi usado |
|---|---|
| `sudo apt install -y hydra` (do guia) | Instalar o Hydra (versão 9.5). |
| `nano brute.sh` | Escrever o script do ataque ([`brute.sh`](brute.sh)). |
| `chmod +x brute.sh` | Dar permissão de execução ao script. Sem isso, `./brute.sh` respondia `Permission denied`. |
| `./brute.sh` | Rodar o script (`./` = "o arquivo desta pasta"). |

O script faz duas coisas: cria a wordlist `senhas.txt` com 28 senhas comuns (usando `cat > senhas.txt <<EOF ... EOF`, que grava no arquivo tudo o que está entre os dois `EOF`) e dispara o Hydra:

```bash
hydra -l "$USUARIO" -P senhas.txt ssh://"$ALVO" -t 4 -V
```
- `-l hacker` → testa o nome que está na variável usuário.
- `-P senhas.txt` → arquivo com as senhas a testar.
- `ssh://192.168.56.103` → serviço e alvo do ataque.
- `-t 4` → 4 tentativas em paralelo.
- `-V` → mostra cada tentativa na tela (`login: hacker password: ...`).

Resultado: 28 tentativas em menos de 1 minuto, nenhuma senha válida, e 9 alertas da regra 100100 no dashboard (origem 192.168.56.104).

## 5. Criar a regra 100100

| Comando | Para que foi usado |
|---|---|
| `sudo nano /var/ossec/etc/rules/local_rules.xml` | Editar o arquivo de regras próprias. |
| `sudo systemctl restart wazuh-manager` | Recarregar as regras. Também corrigiu o manager que falhou depois do kernel panic. |

A regra está em [`local_rules.xml`](local_rules.xml), com cada campo explicado no [README](README.md).

**Testar regra sem atacar** (do guia):
```bash
sudo /var/ossec/bin/wazuh-logtest
```
Ferramenta do Wazuh para testar regras sem fazer o ataque de verdade. Você cola uma linha de log (por exemplo, uma falha de login SSH) e o Wazuh mostra qual regra ela aciona e se viraria alerta. Colando a mesma falha 5 vezes, dá para confirmar se a regra 100100 dispara.

## 6. Verificar e investigar

```bash
sudo systemctl status wazuh-indexer wazuh-manager wazuh-dashboard --no-pager | grep -E "●|Active"
```
- Checa os três serviços de uma vez.
- `--no-pager` → imprime direto, sem a tela de rolagem.
- `| grep -E "●|Active"` → filtra a saída para mostrar quais serviços estão ativos.

| Comando | Para que foi usado |
|---|---|
| `sudo systemctl status filebeat --no-pager \| grep Active` | Ver se o filebeat (que leva os alertas ao indexer) estava rodando, quando os alertas não apareciam no dashboard. |
| `sudo grep -c "100100" /var/ossec/logs/alerts/alerts.log` | Contar quantos alertas da regra 100100 foram gerados (`-c` = contar). O número pode ser maior que o do dashboard, porque o log guarda todos os testes e o dashboard só mostra o período do filtro. |
| `sudo tail -n 40 /var/ossec/logs/alerts/alerts.log` | Ler os últimos alertas completos. |
