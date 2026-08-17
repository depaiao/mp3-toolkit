# MP3 Toolkit v0.1 🎵

Uma ferramenta em shell script experimental e conservadora, concebida para **auditoria, reparo, compressão, normalização e quarentena** de bibliotecas de ficheiros MP3.

---

## 🛡️ Princípio Central: Segurança em Primeiro Lugar

O pilar deste toolkit é a segurança dos teus dados: **Nunca substituir o arquivo original por um candidato não validado rigorosamente.**

* **Reparo e Normalização:** Os candidatos são gerados no **mesmo diretório do original**. Isto reduz o risco de corrupção caso a publicação cruze partições (*filesystem*) e garante uma substituição atómica e segura via `mv`.
* **Compressão Não-Destrutiva:** O processo de compressão nunca modifica o MP3 de origem. O novo arquivo é produzido no diretório de destino e só é publicado de forma definitiva após aprovação em validação estrita.
* **Preservação Máxima:** Se qualquer etapa ou validação falhar, **o original permanece intocado no seu lugar**.

---

## ⚙️ Fluxos de Trabalho (Pipelines)

O script processa os arquivos seguindo rotas lógicas altamente controladas:

### 🔎 Auditoria
`MP3Val + FFmpeg` ➔ `Classificação: OK / WARNING / ERROR`

### 🛠️ Reparo
`Auditoria` ➔ `Remux` ➔ `Validação Estrita` ➔ `Reencode (se necessário)` ➔ `Validação Estrita` ➔ `Backup` ➔ `Publicação`

### 🗜️ Compressão
`LAME` ➔ `Validação Estrita` ➔ `MP3Gain (opcional)` ➔ `Validação Estrita` ➔ `Publicação`

### 🔊 Normalização
`Cópia no mesmo diretório` ➔ `MP3Gain` ➔ `Validação Estrita` ➔ `Backup` ➔ `Publicação`

> **Aviso sobre o MP3Gain:** A normalização é deliberadamente executada como uma etapa separada da compressão. O script não utiliza o parâmetro `-T` no arquivo original. O fluxo cria um candidato temporário, aplica o ganho e valida a integridade antes de realizar a publicação final.

---

## 🔒 Mecanismos de Segurança

* **Modo Simulação (Dry-run):**
  * O *dry-run* de **reparo** analisa os dados, mas não cria arquivos candidatos nem altera o sistema de arquivos.
  * O *dry-run* de **compressão** apenas simula a lógica matemática: não cria a pasta de saída, não gera arquivos temporários e não altera nada.
* **Backups Automáticos:** Os backups preventivos são versionados de forma única, utilizando carimbos de tempo precisos (com nanossegundos), guardados no diretório `.mp3-toolkit/backups/`.
* **Logs Limpos:** O sistema de Logs gera arquivos tabulares (`.TSV`) e sanitiza quebras de linha/CR/tabs para nunca quebrar a formatação da leitura de dados.
* **Configuração Blindada:** O arquivo de configuração não é executado por reflexo (`source`). Todos os caminhos de pastas são armazenados com codificação **Base64** para evitar que qualquer conteúdo arbitrário seja interpretado acidentalmente pelo shell.

---

## 📦 Dependências do Sistema

Certifique-se de que possui os seguintes pacotes instalados no seu sistema:

**Para Auditoria, Reparo e Validação Estrita:**
* `ffmpeg`
* `mp3val`

**Para Compressão (adicional):**
* `lame`
* `ffprobe`
* `mp3gain` *(Opcional: necessário apenas se ativar a normalização pós-compressão)*

---

## 🚀 Instalação e Utilização

Clone o repositório ou descompacte os arquivos na sua máquina e torne os scripts executáveis:

```bash
# Dá permissão de execução aos scripts locais
chmod +x instalar.sh mp3_toolkit.sh lib/*.sh

# Executa o script de boas-vindas
./instalar.sh

# Inicia a interface principal do MP3 Toolkit
./mp3_toolkit.sh
