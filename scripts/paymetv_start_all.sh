#!/bin/bash

set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
source "${SCRIPT_DIR}/commons/util.sh"

app_dir="${ROOT_DIR}/src/main/resources/conf"
streaming_dir="${ROOT_DIR}/src/main/resources/streaming"
database_dir="${ROOT_DIR}/src/main/resources/database"
monitoring_dir="${ROOT_DIR}/src/main/resources/prometheus"
kafka_dir="${ROOT_DIR}/src/main/resources/kafka"
frontend_dir="${ROOT_DIR}/src/main/resources/frontend"
workflow_dir="${ROOT_DIR}/src/main/resources/workflow"
ml_dir="${ROOT_DIR}/src/main/resources/ml"
keda_dir="${ROOT_DIR}/src/main/resources/keda"
ENVIRONMENT="${1:-}"

if [ -z "$ENVIRONMENT" ]; then
  echo -e "${RED}Usage: $0 <ENVIRONMENT>${NC}"
  echo -e "${BLUE}Example: $0 dev${NC}"
  exit 1
fi

# check if the environment name is eith prod dev or local
if [[ "$ENVIRONMENT" != "prod" && "$ENVIRONMENT" != "dev" && "$ENVIRONMENT" != "local" ]]; then
  echo -e "${BLUE}=======================================${NC}"
  echo -e "${RED}Error: ENVIRONMENT must be either prod, dev or local${NC}"
  echo -e "${YELLOW}Example: $0 dev${NC}"
  echo -e "${BLUE}=======================================${NC}"
  exit 1
fi

echo -e "${BLUE}=========================================${NC}"
echo -e "${GREEN}✓ PayMeTV Starting All Deployments${NC}"
echo -e "${BLUE}=========================================${NC}"
echo ""

# Step 1: building frontend
kubectl config set-context --current --namespace=default
echo -e "${YELLOW}Step 0: Building frontend...${NC}"
pushd "$frontend_dir" > /dev/null
./frontend_startup.sh
popd > /dev/null
echo -e "${GREEN}✓ Frontend built${NC}"
echo ""

# Step 2: Starting Kafka app (Paymetv dependes on it)
kubectl config set-context --current --namespace=kafka
echo -e "${YELLOW}Step 5: Starting Kafka app...${NC}"
pushd "$kafka_dir" > /dev/null
./kafka_startup.sh
popd > /dev/null
echo -e "${GREEN}✓ Kafka app started${NC}"
echo ""

# Step 3: Starting Database app
if kubectl get namespace database >/dev/null 2>&1; then
  DATABASE_READY=$(kubectl -n database get deployment mysql-deployment \
    -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null || true)
else
  DATABASE_READY=""
fi

if [ "${DATABASE_READY}" = "True" ]; then
  echo -e "${GREEN}✓ Database namespace exists and MySQL deployment is ready; skipping database startup${NC}"
else
  kubectl config set-context --current --namespace=database
  echo -e "${YELLOW}Step 3: Starting Database app...${NC}"
  pushd "$database_dir" > /dev/null
  ./mysql_startup.sh
  popd > /dev/null
  echo -e "${GREEN}✓ Database app started${NC}"
fi
echo ""

# Step 4: Starting Streaming app
echo -e "${YELLOW}Step 2: Starting Streaming app...${NC}"
kubectl config set-context --current --namespace=streaming
pushd "$streaming_dir" > /dev/null
./lighttpd_startup.sh
popd > /dev/null
echo -e "${GREEN}✓ Streaming app started${NC}"
echo ""

# Step 5: Starting Monitoring app
kubectl config set-context --current --namespace=monitoring
echo -e "${YELLOW}Step 4: Starting Monitoring app...${NC}"
pushd "$monitoring_dir" > /dev/null
./prometheus_startup.sh
sleep 10
# TODO: fix why prometheus is not starting first time
./prometheus_startup.sh
popd > /dev/null
echo -e "${GREEN}✓ Monitoring app started${NC}"
echo ""

# Step 6: Starting Workflow app
kubectl config set-context --current --namespace=workflow
echo -e "${YELLOW}Step 5: Starting Workflow app...${NC}"
pushd "$workflow_dir" > /dev/null
./workflow_startup.sh
popd > /dev/null
echo -e "${GREEN}✓ Workflow app started${NC}"
echo ""

# Must start after database and workflow
# Step 7: Starting Paymetv app
echo -e "${YELLOW}Step 1: Starting Paymetv app...${NC}"
echo -e "${YELLOW}Setting namespace to ${NAMESPACE-default}...${NC}"
kubectl config set-context --current --namespace=${NAMESPACE-default}
echo -e "${GREEN}✓ Namespace set...${NC}"

echo -e "${YELLOW}Deploying Paymetv app...${NC}"
kubectl config set-context --current --namespace=${NAMESPACE-default}
pushd $app_dir > /dev/null
./setup_cert_manager.sh ${ENVIRONMENT}
popd > /dev/null
echo -e "${GREEN}✓ Paymetv app started${NC}"
echo ""

# The LocalEmu wrapper skips ML because its image is built locally and is not
# available from the cluster registry without an image import or registry push.
if [[ "${PAYMETV_SKIP_ML:-false}" != "true" ]]; then
  echo -e "${YELLOW}Step 7: Starting ML trainer app...${NC}"
  pushd "$ml_dir" > /dev/null
  ./ml_startup.sh "${ENVIRONMENT}"
  popd > /dev/null
  echo -e "${GREEN}✓ ML trainer app started${NC}"
  echo "  ✓ ML scripts API - https://paymetv.co.uk/ml"
  echo ""
fi

# Must start after database and workflow
# Step 7: Starting Paymetv app
echo -e "${YELLOW}Step 1: Starting Paymetv app...${NC}"
echo -e "${YELLOW}Setting namespace to default...${NC}"
kubectl config set-context --current --namespace=default
echo -e "${GREEN}✓ Namespace set...${NC}"

echo -e "${YELLOW}Deploying Paymetv app...${NC}"
kubectl config set-context --current --namespace=default
pushd "$app_dir" > /dev/null
./setup_cert_manager.sh ${ENVIRONMENT}
popd > /dev/null
echo -e "${GREEN}✓ Paymetv app started${NC}"
echo ""

## Step 8: Starting ML trainer app
#echo -e "${YELLOW}Step 7: Starting ML trainer app...${NC}"
#pushd "$ml_dir" > /dev/null
#./ml_startup.sh "${ENVIRONMENT}"
#popd > /dev/null
#echo -e "${GREEN}✓ ML trainer app started${NC}"
#echo "  ✓ ML scripts API - https://paymetv.co.uk/ml"
#echo ""

# KEDA must start after the ML namespace/service exist and after the app startup
# has installed the environment's ClusterIssuer.
if [[ "${PAYMETV_SKIP_KEDA:-false}" != "true" ]]; then
  echo -e "${YELLOW}Starting KEDA autoscaling...${NC}"
  pushd "$keda_dir" > /dev/null
  ./keda_startup.sh "${ENVIRONMENT}"
  popd > /dev/null
  echo -e "${GREEN}✓ KEDA autoscaling started${NC}"
fi


# Final Summary
echo -e "${BLUE}=========================================${NC}"
echo -e "${GREEN}✓ All Deployments Started!${NC}"
echo -e "${BLUE}=========================================${NC}"
echo ""
echo "Deployment components:"
echo "  ✓ Kafka Application - http://localhost:8082"
echo "  ✓ PayMeTV Application - http://localhost:8080"
echo "  ✓ Streaming Application - http://localhost:3000"
echo "  ✓ Database Application - http://localhost:3306"
echo "  ✓ Monitoring Application Grafana - http://localhost:3010"
echo "  ✓ Monitoring Application Prometheus - http://localhost:9090"
echo "  ✓ Monitoring Application Alertmanager - http://localhost:9094"
echo "  ✓ Workflow Application Temporal UI - http://localhost:8088"
if [[ "${PAYMETV_SKIP_ML:-false}" != "true" ]]; then
  echo "  ✓ ML Scripts API - https://paymetv.co.uk/ml"
fi
echo ""
echo -e "$RED Note: It may take a few minutes for all applications to be ready.${NC}"
echo ""
echo -e "${GREEN}Setup completed successfully!${NC}"
