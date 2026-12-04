# azure-iot-operations

## Overview

This repo contains the deployment definition of Azure IoT Operations (AIO) and allows for
AIO to be deployed to an Arc-enabled K8s cluster. This repository does not encourage pull requests, as the repo is 
meant for publicly sharing the releases of AIO and not shared development of AIO.

Please see the [Azure IoT Operations documentation](https://aka.ms/AIOdocs) for more information. To learn how to 
deploy AIO, see the [Deploy to cluster documentation](https://learn.microsoft.com/en-us/azure/iot-operations/deploy-iot-ops/howto-deploy-iot-operations?tabs=github#deploy-extensions).

## Deployment and monitoring assets

- [Unified observability dashboard](samples/observability/instructions.md): Grafana
  dashboard combining Azure IoT Operations metrics and logs.
- [Tanzu configuration](samples/tanzu-config/README.md): namespace Pod Security
  Admission configuration for Tanzu deployments.
- [ACSA configuration](samples/acsa-config/README.md): Kubernetes role binding for
  the Azure Arc Kubernetes resource bridge.

## Trademarks
This project may contain trademarks or logos for projects, products, or services. Authorized use of Microsoft trademarks or logos is 
subject to and must follow [Microsoft’s Trademark & Brand Guidelines](https://www.microsoft.com/en-us/legal/intellectualproperty/trademarks/usage/general). Use of Microsoft trademarks or logos in modified versions of this
project must not cause confusion or imply Microsoft sponsorship. Any use of third-party trademarks or logos are subject to those 
third-party’s policies.

## Terms of Use
Please see [Supplemental Terms of Use for Microsoft Azure Previews.](https://azure.microsoft.com/en-us/support/legal/preview-supplemental-terms/)

## Contributing
Please see [Contributing.](https://github.com/Azure/azure-iot-operations/blob/main/CONTRIBUTING.md)

## Feedback and Questions
For product feedback, provide feedback at [feedback.azure.com](https://feedback.azure.com/d365community/forum/20152d6e-6a76-ee11-8179-000d3a1abe9e).

For any questions, get help at [Microsoft Q&A Azure IoT Operations](https://learn.microsoft.com/en-us/answers/tags/464/azure-iot-operations).

## Reporting Security Issues
Please see [Security.](https://github.com/Azure/azure-iot-operations/blob/main/SECURITY.md)
