# Camino A de la semana 4: arranca AWS Emulator y apunta el AWS CLI a él.
# Uso (con "source", no con "bash"): source dias/21-ecs-fargate/emulador.sh
# Para volver a AWS real, abre una terminal nueva.

PUERTO=9297
DIR_EMU="$HOME/.aws/emulator/$PUERTO"

if ! command -v aws-emulator >/dev/null; then
  echo "❌ No encontré aws-emulator."
  echo "   💡 En Linux se instala con un .deb o .rpm: https://docs.aws.amazon.com/emulator/latest/userguide/getting-started-linux.html"
  return 1 2>/dev/null || exit 1
fi

salud() { curl -sf --cacert "$DIR_EMU/ca.pem" "https://127.0.0.1:$PUERTO/__admin/health" >/dev/null 2>&1; }

if ! salud; then
  # Se apaga solo tras 2 horas sin llamadas. Todo vive en memoria: al apagarse, se borra.
  nohup aws-emulator --telemetry off --idle-timeout 7200 > "$HOME/aws-emulator.log" 2>&1 &
  for _ in $(seq 30); do salud && break; sleep 1; done
fi

if ! salud; then
  echo "❌ El emulador no responde. Mira el log: $HOME/aws-emulator.log"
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
  echo "✅ Esta terminal habla con AWS Emulator (cuenta 000000000000). Nada de lo que hagas aquí cuesta."
else
  echo "❌ El AWS CLI no llega al emulador. Revisa que tengas AWS CLI v2."
fi
