#!/bin/bash
# Example AutoOps installation command for macOS
# Replace {{username}} and {{password}} with your actual Elasticsearch credentials

./install_autoops_macos.sh \
--version 9.2.4 \
--token 'da-token' \
--otel-endpoint 'https://otel-auto-ops.us-east-2.aws.svc.elastic.cloud' \
--ccm-api-key 'essu_.....' \
--temp-resource-id 'da-id' \
--es-endpoint 'http://localhost:9200' \
--es-username '{{username}}' \
--es-password '{{password}}'