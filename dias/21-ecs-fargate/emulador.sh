# Camino A de la semana 4: arranca AWS Emulator y apunta el AWS CLI a él.
# Uso (con "source", no con "bash"): source dias/21-ecs-fargate/emulador.sh
# Si falta el AWS CLI o el emulador, los instala (en Linux, con sudo, como en el Codespace).
# Para volver a AWS real, abre una terminal nueva.

PUERTO=9297
DIR_EMU="$HOME/.aws/emulator/$PUERTO"
ok() { printf '\033[32m✓\033[0m %s\n' "$1"; }
falla() { printf '\033[31m✗\033[0m %s\n' "$1"; }

case "$(uname -m)" in
  x86_64) cli_arch="x86_64"; deb_arch="amd64" ;;
  aarch64 | arm64) cli_arch="aarch64"; deb_arch="arm64" ;;
esac

if ! command -v aws >/dev/null && [ "$(uname -s)" = "Linux" ]; then
  echo "Instalando el AWS CLI v2..."
  tmp_cli="$(mktemp -d)"
  curl -fsSLo "$tmp_cli/awscliv2.zip" "https://awscli.amazonaws.com/awscli-exe-linux-${cli_arch}.zip" \
    && (cd "$tmp_cli" && unzip -q awscliv2.zip && sudo ./aws/install >/dev/null)
  rm -rf "$tmp_cli"
fi
if ! command -v aws >/dev/null; then
  falla "No encontré el AWS CLI. Instálalo: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
  return 1 2>/dev/null || exit 1
fi

if ! command -v aws-emulator >/dev/null && [ "$(uname -s)" = "Linux" ] && command -v apt-get >/dev/null; then
  echo "Instalando AWS Emulator..."
  tmp_emu="$(mktemp -d)"
  curl -fsSLo "$tmp_emu/aws-emulator.deb" "https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest/aws-emulator_${deb_arch}.deb" \
    && sudo apt-get install -y "$tmp_emu/aws-emulator.deb" >/dev/null 2>&1
  rm -rf "$tmp_emu"
fi
if ! command -v aws-emulator >/dev/null; then
  falla "No encontré aws-emulator. Mira cómo instalarlo: https://docs.aws.amazon.com/emulator/latest/userguide/getting-started-linux.html"
  return 1 2>/dev/null || exit 1
fi

salud() { curl -sf --cacert "$DIR_EMU/ca.pem" "https://127.0.0.1:$PUERTO/__admin/health" >/dev/null 2>&1; }

if ! salud; then
  # Se apaga solo tras 2 horas sin llamadas. Todo vive en memoria: al apagarse, se borra.
  nohup aws-emulator --telemetry off --idle-timeout 7200 > "$HOME/aws-emulator.log" 2>&1 &
  for _ in $(seq 30); do salud && break; sleep 1; done
fi

if ! salud; then
  falla "El emulador no responde. Mira el log: $HOME/aws-emulator.log"
  return 1 2>/dev/null || exit 1
fi

# Que ninguna credencial real se cuele en esta terminal.
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
export AWS_ENDPOINT_URL="https://127.0.0.1:$PUERTO"
export AWS_SHARED_CREDENTIALS_FILE="$DIR_EMU/emulator_credentials"
export AWS_CONFIG_FILE="$DIR_EMU/config"
export AWS_CA_BUNDLE="$DIR_EMU/ca.pem"
export AWS_EC2_METADATA_DISABLED=true
export AWS_DISABLE_HOST_PREFIX_INJECTION=true
export AWS_REGION=us-east-2
export AWS_DEFAULT_REGION=us-east-2
export AWS_PAGER=""

if [ "$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" = "000000000000" ]; then
  ok "Esta terminal habla con AWS Emulator (cuenta 000000000000). Nada de lo que hagas aquí cuesta."
else
  falla "El AWS CLI no llega al emulador. Revisa que tengas AWS CLI v2."
fi
