#!/bin/bash

source ./utils.sh

DEPLOY_LANGFUSE=true
if [ "$1" == "lf" ]; then
  DEPLOY_LANGFUSE=true
elif [ "$1" == "nolf" ]; then
  DEPLOY_LANGFUSE=false
fi

msg "Starting Total View Composition..."

if [ ! -f ./CONF_DOCKER_GTW ];
then
    # trace "Configuring ./CONF_DOCKER_GTW with default Gateway of 172.20.0.1. If IRIS Adaptive Analytics doesn't start with this default configuration, please read the README.md file."
    printf "172.20.0.1" >> ./CONF_DOCKER_GTW
fi

if [ ! -f ./CONF_DOCKER_SUBNET ];
then
    # trace "Configuring ./CONF_DOCKER_SUBNET with default Gateway of 172.20.0.1. If IRIS Adaptive Analytics doesn't start with this default configuration, please read the README.md file."
    printf "172.20.0.0/16" >> ./CONF_DOCKER_SUBNET
fi

if [ ! -f ./CONF_FRONTEND_LOCAL_PORT ];
then
    # trace "Configuring ./CONF_FRONTEND_LOCAL_PORT with default host port for Angular frontend."
    printf "8081" >> ./CONF_FRONTEND_LOCAL_PORT
fi

if [ ! -f ./CONF_IRIS_LOCAL_JDBC_PORT ];
then
    # trace "Configuring ./CONF_IRIS_LOCAL_JDBC_PORT with default host port for IRIS JDBC."
    printf "41972" >> ./CONF_IRIS_LOCAL_JDBC_PORT
fi

if [ ! -f ./CONF_IRIS_LOCAL_WEB_PORT ];
then
    # trace "Configuring ./CONF_IRIS_LOCAL_WEB_PORT with default host port for IRIS Management Portal."
    printf "42773" >> ./CONF_IRIS_LOCAL_WEB_PORT
fi

source ./conf.sh

if [ "$DEPLOY_LANGFUSE" == "true" ]; then
  source ./export-langfuse-config.sh
  export DEBUGGER_METHOD="Langfuse"
  msg "Langfuse deployment enabled."
fi

if [ ! -f ./licenses/iris.key ];
then
    exit_with_error "Could not find file './licenses/iris.key'."
fi

# IDS's encryption key is kept in ./iris-volumes/encryptionkeys, with the data it encrypted.
# Compositions created before 2.14.1 kept it inside the IRIS container, which an upgrade
# replaces: copy it out first, or IDS can't read its data after the upgrade.
if [ ! -f ./iris-volumes/encryptionkeys/EncryptionKeyFile ];
then
    mkdir -p ./iris-volumes/encryptionkeys
    chmod og+rwx ./iris-volumes/encryptionkeys
    if docker inspect ids-business360-iris-1 >/dev/null 2>&1;
    then
        # Older compositions also kept IRIS's write image journal and journals in the container, and
        # their stop.sh could kill IRIS before it shut down. Let the old container recover and shut
        # down cleanly before it is replaced, or the upgraded IRIS will not let anyone log in.
        msg "Shutting down the existing IDS container cleanly before upgrading it (this takes a minute or two)..."
        if docker start ids-business360-iris-1 >/dev/null 2>&1;
        then
            for i in $(seq 1 120); do
                [ "$(docker inspect ids-business360-iris-1 --format '{{.State.Health.Status}}' 2>/dev/null)" = "healthy" ] && break
                sleep 5
            done
            docker stop -t 300 ids-business360-iris-1 >/dev/null
        else
            msg "Could not start the existing IDS container to shut it down cleanly. If nobody can log in to the upgraded IDS, run ./remove.sh (it deletes your data) and ./start.sh again."
        fi
        msg "Keeping the encryption key of the existing IDS container..."
        docker cp ids-business360-iris-1:/intersystems/encryptionkeys/EncryptionKeyFile ./iris-volumes/encryptionkeys/EncryptionKeyFile
        exit_if_error "Could not copy the encryption key out of the existing IDS container."
        chmod og+rw ./iris-volumes/encryptionkeys/EncryptionKeyFile
    fi
fi

# trace "Making sure ./iris-volumes has the files-dir folder"
if [ ! -d ./iris-volumes/files-dir ];
then
    mkdir -p ./iris-volumes/files-dir
    chmod og+rwx ./iris-volumes/files-dir
fi

# trace "Making sure ./irisaa-volumes can be writable for other users so that atscale inside the container can create its conf and data folders..."
chmod o+rwx ./iris-volumes

COMPOSE_FILES="-f docker-compose.yml"
if [ "$DEPLOY_LANGFUSE" == "true" ]; then
  COMPOSE_FILES="$COMPOSE_FILES -f docker-compose.langfuse.yml"
fi

REMOVE_ORPHANS=""
if [ "$DEPLOY_LANGFUSE" == "true" ]; then
  REMOVE_ORPHANS="--remove-orphans"
fi

# trace "Starting the composition..."
docker compose $COMPOSE_FILES up --quiet-pull $REMOVE_ORPHANS -d
exit_if_error "Could not start composition."

msg "Total View Composition started."
msg "You may want to use some of the logs-*.sh scripts to see if all the containers have finished starting."
