#!/bin/bash

set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
KUBECONFIG="${KUBECONFIG:-${HOME}/.kube/localemu-paymetv-eks}"
export KUBECONFIG

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ ! -f "${KUBECONFIG}" ]; then
  echo -e "${RED}Error: kubeconfig not found: ${KUBECONFIG}${NC}"
  exit 1
fi

if ! command -v kubectl >/dev/null 2>&1; then
  echo -e "${RED}Error: kubectl is required but was not found in PATH${NC}"
  exit 1
fi

if ! kubectl cluster-info >/dev/null 2>&1; then
  echo -e "${RED}Error: unable to connect to the cluster using ${KUBECONFIG}${NC}"
  exit 1
fi

echo -e "${BLUE}=========================================${NC}"
echo -e "${GREEN}✓ PayMeTV LocalEmu Deployment${NC}"
echo -e "${BLUE}=========================================${NC}"
echo "Kubeconfig: ${KUBECONFIG}"
echo "Context: $(kubectl config current-context)"
echo ""

echo -e "${YELLOW}Starting PayMeTV and its supporting deployments...${NC}"
export LOCALEMU_IMPORT_IMAGES=true
"${SCRIPT_DIR}/paymetv_start_all.sh" local

PORT_FORWARD_PID_FILE="${ROOT_DIR}/.paymetv-localemu-portforward.pid"
echo -e "${YELLOW}Exposing PayMeTV on host port 8081...${NC}"
PORT_FORWARD_ADDRESS="0.0.0.0" bash "${ROOT_DIR}/src/main/resources/port_forward.sh" start default svc/paymetv-app-service 8081:80 "${PORT_FORWARD_PID_FILE}" "PayMeTV app"
for attempt in {1..30}; do
  if curl -fsS -o /dev/null http://127.0.0.1:8081/; then
    break
  fi
  sleep 2
done
curl -fsS -o /dev/null http://127.0.0.1:8081/
echo -e "${GREEN}✓ PayMeTV returned HTTP 200 at http://127.0.0.1:8081/${NC}"

echo -e "${YELLOW}Exposing the ML health endpoint on host port 18082...${NC}"
ML_PORT_FORWARD_PID_FILE="${ROOT_DIR}/.ml-localemu-portforward.pid"
PORT_FORWARD_ADDRESS="0.0.0.0" bash "${ROOT_DIR}/src/main/resources/port_forward.sh" start ml svc/ml-trainer 18082:8080 "${ML_PORT_FORWARD_PID_FILE}" "ML trainer"
for attempt in {1..30}; do
  if curl -fsS -o /dev/null http://127.0.0.1:18082/healthz; then
    break
  fi
  sleep 2
done
curl -fsS -o /dev/null http://127.0.0.1:18082/healthz
echo -e "${GREEN}✓ ML health endpoint returned HTTP 200 at http://127.0.0.1:18082/healthz${NC}"

echo ""
echo -e "${YELLOW}External service addresses:${NC}"
for service in \
  "default/paymetv-app-service" \
  "ingress-nginx/ingress-nginx-controller" \
  "monitoring/fastapi-app"; do
  namespace="${service%%/*}"
  name="${service##*/}"
  if kubectl -n "${namespace}" get service "${name}" >/dev/null 2>&1; then
    address="$(kubectl -n "${namespace}" get service "${name}" -o jsonpath='{range .status.loadBalancer.ingress[*]}{.ip}{.hostname}{" "}{end}')"
    ports="$(kubectl -n "${namespace}" get service "${name}" -o jsonpath='{range .spec.ports[*]}{.port}{" "}{end}')"
    if [ -n "${address}" ]; then
      echo "  ${namespace}/${name}: ${address} (ports ${ports})"
    else
      echo -e "  ${namespace}/${name}: ${YELLOW}waiting for LoadBalancer address (ports ${ports})${NC}"
    fi
  fi
done

echo ""
echo "PayMeTV host endpoint: http://127.0.0.1:8081/ (bound on all host interfaces)"
echo "ML health endpoint: http://127.0.0.1:18082/healthz (bound on all host interfaces)"
echo "PayMeTV ingress host: https://paymetv.co.uk"
echo "Point paymetv.co.uk to the ingress-nginx-controller LoadBalancer address above to access it outside the cluster."
echo "The app LoadBalancer is also reachable directly on port 80 when its address is assigned."
echo -e "${GREEN}Setup completed successfully!${NC}"
