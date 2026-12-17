# Laboratório SIEM com Wazuh: detecção de força bruta SSH

Laboratório caseiro de **blue team / SOC**: Montei um SIEM com o Wazuh usando uma VM Ubuntu como servidor, subi outra VM Linux como alvo (com o agente do Wazuh instalado) e, a partir de uma terceira VM atacante, ataquei ela com força bruta SSH automatizada (Hydra). Criei uma regra de detecção própria, mapeada no MITRE ATT&CK (T1110).

> **Aviso:** ambiente 100% isolado (rede host-only do VirtualBox), criado para estudo. Nenhum sistema de terceiros foi atacado. As senhas da wordlist são exemplos públicos e nenhuma credencial real aparece nos prints.

### Resumo em 30 segundos

| | |
|---|---|
| **Situação** | Uma falha de login isolada é ruído. Dezenas de falhas seguidas do mesmo IP são um ataque. |
| **O que fiz** | SIEM Wazuh 4.14.11 + agente num endpoint Ubuntu + script Bash que dispara o Hydra contra o SSH + regra de correlação própria. |
| **Resultado** | 28 tentativas de senha em menos de 1 minuto viraram alertas de **nível 10** da regra **100100**, com IP de origem, máquina afetada e técnica **MITRE T1110 – Brute Force**. |
| **Competências** | Instalação e operação de SIEM, coleta de logs com agente, análise de logs de autenticação, escrita de regras de detecção, automação com Bash, troubleshooting de serviços Linux, redes virtuais. |

---

## Arquitetura

| Máquina | Função | Sistema |
|---|---|---|
| Notebook | Host do VirtualBox e acesso ao dashboard | Windows 11 |
| `wazuh-server` | Servidor do Wazuh (indexer, manager e dashboard) | Ubuntu Server 24.04 |
| `ubuntu-alvo` | Máquina monitorada pelo agente Wazuh | Ubuntu 24.04 |
| `atacante` | Origem do ataque com Hydra | Ubuntu Server 24.04 |

Todas as VMs ficam em uma rede **host-only** do VirtualBox, isolada da internet e da rede de casa.

![VMs ubuntu-alvo e wazuh-server ligadas no VirtualBox](images/00-vms.png)

Na imagem, as duas VMs estão ligadas ao mesmo tempo. O `wazuh-server` funciona como servidor: é ele que recebe os logs e mantém o painel web do Wazuh no ar. O `ubuntu-alvo` precisa estar ligado junto, porque é a máquina que vai sofrer o ataque com o Hydra e enviar os registros para o servidor.

## Passo a passo (resumo)

Os comandos completos, com explicação de cada parte, estão em **[COMANDOS.md](COMANDOS.md)**.

1. **Servidor Wazuh:** instalação com o script oficial, usando o comando `wazuh-install.sh -a`. Ao final, o dashboard fica acessível pelo navegador, usando como endereço o IP da própria máquina servidora.
2. **Máquina alvo:** instalação do Ubuntu na VM, como em qualquer instalação comum de Linux. Em seguida, instalação do agente Wazuh, que passa a enviar os logs da máquina para o servidor.
3. **Regra própria:** criação da regra **100100** no arquivo de regras do Wazuh (detalhes abaixo).
4. **Ataque automatizado:** na VM `atacante`, o script [`brute.sh`](brute.sh) cria uma lista de 28 senhas comuns e usa o Hydra para testá-las contra o SSH da máquina alvo.
5. **Detecção:** a cada 5 tentativas de login vindas do mesmo IP em 2 minutos, a regra 100100 é disparada.

### O script de ataque

![Script brute.sh no nano](images/09-hydra-script.png)

Script utilizado para realizar o ataque de força bruta.

![Hydra em execução: 28 tentativas, nenhuma senha válida](images/10-hydra-execucao.png)

Ataque em andamento: o Hydra testa uma senha de cada vez, de forma automática, sem que seja preciso digitá-las manualmente.

## A regra de detecção (100100)

Para detectar o ataque, acessei o arquivo de regras do Wazuh (`/var/ossec/etc/rules/local_rules.xml`) e criei a minha própria regra. Uma cópia está em [`local_rules.xml`](local_rules.xml).

```xml
<group name="local,sshd,brute_force,">
  <rule id="100100" level="10" frequency="5" timeframe="120">
    <if_matched_sid>5710</if_matched_sid>
    <same_srcip />
    <description>Forca bruta SSH: 5 falhas de login do mesmo IP em 2 minutos</description>
    <mitre>
      <id>T1110</id>
    </mitre>
  </rule>
</group>
```

**O que este bloco de código executa como regra no Wazuh:** se ocorrerem 5 falhas de login SSH com usuário inexistente (regra nativa 5710), vindas do mesmo IP, em até 2 minutos, o Wazuh gera um alerta de nível 10, associado à técnica T1110 (*Brute Force*) do MITRE ATT&CK.

Depois de salvar, a regra é carregada com `sudo systemctl restart wazuh-manager`.

![Regra 100100 no local_rules.xml](images/05-regra-100100-xml.png)

## Evidências

**Alertas gerados pelo ataque.** No *Threat Hunting*, filtrando `rule.id: 100100`, aparecem **9 alertas** de nível 10 no agente `ubuntu-alvo`, todos dentro do minuto em que o Hydra rodou.

![Lista de alertas da regra 100100](images/11-alertas-100100-hydra.png)

**De onde veio o ataque.** O detalhe do alerta mostra a máquina afetada (`agent.name: ubuntu-alvo`), o IP de origem do ataque (`data.srcip`, que é o da VM atacante), o decoder `sshd` e a linha de log original (`full_log`).

![Detalhe do alerta: agente, origem e log original](images/12-detalhe-alerta-origem.png)

**Por que é força bruta.** O campo `previous_output` traz as falhas anteriores que foram correlacionadas, e o alerta já chega classificado: `rule.frequency: 5`, `rule.level: 10`, **MITRE T1110 – Brute Force**, tática **Credential Access**.

![Detalhe do alerta: correlação e MITRE ATT&CK](images/13-detalhe-alerta-mitre.png)

## Como o projeto evoluiu

Comecei de forma manual: usei o meu próprio computador com Windows para fazer o ataque inicial, digitando `ssh hacker@...` com senhas erradas várias vezes. Com isso, vi as falhas chegarem ao Wazuh e escrevi a primeira versão da regra 100100. Depois, para simular um atacante real, criei a VM `atacante` e automatizei o ataque com Bash e Hydra: 28 tentativas em menos de 1 minuto, em vez de digitar senha por senha.

### Prints da fase manual

![Ataque manual pelo PowerShell com senhas erradas](images/08-ataque-powershell.png)
![Alertas da regra 100100 no ataque manual](images/06-alerta-100100.png)

## Desafios e aprendizados

1. **Ubuntu 26.04 travando:** a primeira VM tinha *rcu stalls* e *soft lockups*. Refiz o servidor em **Ubuntu 24.04 LTS** e ajustei os recursos de cada VM para rodar todas no mesmo notebook.
   *Aprendizado:* usar versões com suporte oficial e planejar recursos antes de montar o lab.
2. **Kernel panic e manager fora do ar:** depois de um reboot, o `wazuh-manager` falhou por *timeout* porque subiu antes do indexer. Diagnostiquei com `systemctl status` e resolvi com `systemctl restart wazuh-manager`.
   *Aprendizado:* serviços dependem uns dos outros; ler o status e o log antes de mexer.
3. **Alertas no log, mas não no dashboard:** o filebeat iniciou antes do indexer, e os alertas demoraram a aparecer.
   *Aprendizado:* conhecer o caminho do dado (agente → manager → filebeat → indexer → dashboard) ajuda a achar onde ele parou.
4. **Script sem permissão:** `./brute.sh` respondeu `Permission denied`. Resolvi com `chmod +x brute.sh`.
   *Aprendizado:* no Linux, um arquivo só roda como programa se tiver permissão de execução.
5. **Um ataque, vários alertas:** um único ataque gerou 9 alertas iguais. Para um analista de SOC isso é ruído.
   *Aprendizado:* uma boa regra não apenas detecta, mas também evita alertas repetidos.

## 🧰 Tecnologias

Wazuh 4.14.11 · Ubuntu Server 24.04 LTS · VirtualBox · OpenSSH · Hydra 9.5 · Bash · MITRE ATT&CK

## 📁 Estrutura do repositório

```
wazuh-siem-lab/
├── README.md          ← explicação do projeto 
├── COMANDOS.md        ← todos os comandos, explicados
├── local_rules.xml    ← a regra 100100
├── brute.sh           ← script do ataque com Hydra
└── images/            ← prints usados acima
```

---

**Autora:** Sarah · [LinkedIn](https://www.linkedin.com/in/sarahdiasv/)
