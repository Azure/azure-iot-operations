import * as types from './types.bicep'
import * as utils from './utils.bicep'

/*****************************************************************************/
/*                          Deployment Parameters                            */
/*****************************************************************************/

/*                          Cluster Parameters                               */
///////////////////////////////////////////////////////////////////////////////

@description('Name of the existing arc-enabled cluster where AIO will be deployed.')
param clusterName string

@description('The namespace on the cluster to deploy to.')
param clusterNamespace string = 'azure-iot-operations'

@allowed([
  'eastus'
  'eastus2'
  'westus'
  'westus2'
  'westus3'
  'westeurope'
  'northeurope'
  'eastus2euap'
  'germanywestcentral'
  'southcentralus'
  'usgovvirginia'
])
@description('Location of the existing arc-enabled cluster where AIO will be deployed.')
param clusterLocation string = any(resourceGroup().location)

/*                          Custom Location Parameters                       */
///////////////////////////////////////////////////////////////////////////////

@description('Name of the custom location where AIO will be deployed.')
param customLocationName string?

@description('List of cluster extension IDs for the custom location.')
param clExtensionIds string[]

/*                             Instance Parameters                           */
///////////////////////////////////////////////////////////////////////////////
@description('Name of the AIO instance to be created.')
param aioInstanceName string?

@description('User assigned identity resource id to assign to the AIO instance.')
param userAssignedIdentity string?

@description('Schema Registry Id used to reference the namespace to be passed in to the to be passed to Instance.')
param schemaRegistryId string

@description('Existing Azure Device Registry namespace resource ID to be passed in to the AIO Instance.')
param adrNamespaceId string?

@description('AIO Instance features.')
param features types.Features?

@description('AIO Instance SKU name. Leave unset for the RP default.')
param sku ('Standard' | 'Essentials')?

/*                              Broker Parameters                            */
///////////////////////////////////////////////////////////////////////////////

@description('Configuration for the AIO Broker services deployed for AIO')
param brokerConfig types.BrokerConfig?

/*                                TLS Parameters                             */
///////////////////////////////////////////////////////////////////////////////

@description('Trust bundle config for AIO.')
param trustConfig types.TrustConfig = {
  source: 'SelfSigned'
}

/*                               Other Parameters                            */
///////////////////////////////////////////////////////////////////////////////

@description('Instance count for the default dataflow profile. The default is 1.')
param defaultDataflowInstanceCount int = 1

@description('Advanced Configuration for development')
param advancedConfig types.AdvancedConfig = {}

/*****************************************************************************/
/*                                Constants                                  */
/*****************************************************************************/

var VERSIONS = {
  iotOperations: '1.5.87'
  connectors: '1.5.104'
}

var TRAINS = {
  iotOperations: 'stable'
}

var FAIRFAX_VERSIONS = {
  iotOperations: '1.5.87'
}

var FAIRFAX_TRAINS = {
  iotOperations: 'stable'
}

var FAIRFAX_AIO_CONFIGURATION_SETTINGS = {
  'schemaRegistry.values.armSchemaRegistry.baseUrl': 'https://management.usgovcloudapi.net'
  'schemaRegistry.values.armSchemaRegistry.audience': 'https://management.core.usgovcloudapi.net/'

  // The umbrella chart copies its top-level Azure configuration into every
  // component chart. Setting this under dataFlows.values is ineffective because
  // that nested Azure map is overwritten during the copy, leaving the dataflow
  // webhook in Public cloud mode.
  'Azure.Cluster.Cloud': 'AZUREUSGOVERNMENTCLOUD'
}

/********************************************************************************/
/*                                Variables                                     */
/********************************************************************************/
var IS_FAIRFAX = environment().name == 'AzureUSGovernment'
var DEFAULT_VERSIONS = IS_FAIRFAX ? FAIRFAX_VERSIONS : VERSIONS
var DEFAULT_TRAINS = IS_FAIRFAX ? FAIRFAX_TRAINS : TRAINS
var HASH = advancedConfig.?resourceSuffix ?? take(uniqueString(resourceGroup().id, clusterName, clusterNamespace), 5)
var AIO_EXTENSION_SUFFIX = take(uniqueString(cluster.id), 5)
var CUSTOM_LOCATION_NAMESPACE = clusterNamespace

var AIO_EXTENSION_SCOPE = {
  cluster: {
    releaseNamespace: clusterNamespace
  }
}
var customerManagedTrust = trustConfig.source == 'CustomerManaged'
var ISSUER_NAME = customerManagedTrust ? trustConfig.settings.issuerName : '${clusterNamespace}-aio-certificate-issuer'
var TRUST_CONFIG_MAP = customerManagedTrust
  ? trustConfig.settings.configMapName
  : '${clusterNamespace}-aio-ca-trust-bundle'
var TRUST_CONFIG_MAP_KEY = customerManagedTrust
  ? trustConfig.settings.configMapKey
  : 'ca.crt'

// OPC UA connector coordinates. These mirror the `connectors` block of
// AioExtension/helm/aio/values.yaml, but are inlined rather than read with
// loadYamlContent() because Deployment/ is published standalone to the public
// Azure/azure-iot-operations GitHub release and that drop contains no AioExtension/
// (see PR 16958181). They are kept in sync automatically by
// .pipelines/scripts/extension/create-pull-request.sh.
// All four are overridable per-deployment via advancedConfig.
var OPCUA_CONNECTOR_VERSION = advancedConfig.?connectors.?version ?? VERSIONS.connectors
var CONNECTORS_CHART_REGISTRY = advancedConfig.?connectors.?registry ?? 'mcr.microsoft.com'
var CONNECTORS_CHART_REPOSITORY = advancedConfig.?connectors.?repository ?? 'azureiotoperations/aio-connectors/helmchart/microsoft-aio-connectors'
var CONNECTORS_IMAGE_REGISTRY = advancedConfig.?connectors.?imageRegistry ?? 'mcr.microsoft.com'

var MQTT_SETTINGS = {
  brokerListenerServiceName: 'aio-broker'
  brokerListenerPort: 18883
  brokerListenerHost: 'aio-broker.${CUSTOM_LOCATION_NAMESPACE}'
  serviceAccountAudience: 'aio-internal'
}

var BROKER_CONFIG = {
  frontendReplicas: brokerConfig.?frontendReplicas ?? 2
  frontendWorkers: brokerConfig.?frontendWorkers ?? 2
  backendRedundancyFactor: brokerConfig.?backendRedundancyFactor ?? 2
  backendWorkers: brokerConfig.?backendWorkers ?? 2
  backendPartitions: brokerConfig.?backendPartitions ?? 2
  memoryProfile: brokerConfig.?memoryProfile ?? 'Medium'
  serviceType: brokerConfig.?serviceType ?? 'ClusterIp'
  persistence: brokerConfig.?persistence
  diagnostics: brokerConfig.?diagnostics
}

/*****************************************************************************/
/*         Existing Arc-enabled cluster where AIO will be deployed.          */
/*****************************************************************************/

resource cluster 'Microsoft.Kubernetes/connectedClusters@2021-03-01' existing = {
  name: clusterName
}

/*****************************************************************************/
/*                      Azure IoT Operations Meta Operator.                  */
/*****************************************************************************/

var defaultAioConfigurationSettings = {
  AgentOperationTimeoutInMinutes: '120'
  'connectors.image.tag': OPCUA_CONNECTOR_VERSION
  'connectors.image.registry': CONNECTORS_CHART_REGISTRY
  'connectors.image.repository': CONNECTORS_CHART_REPOSITORY
  'connectors.values.image.registry': CONNECTORS_IMAGE_REGISTRY
  'connectors.values.mqttBroker.address': 'mqtts://${MQTT_SETTINGS.brokerListenerHost}:${MQTT_SETTINGS.brokerListenerPort}'
  'connectors.values.mqttBroker.serviceAccountTokenAudience': MQTT_SETTINGS.serviceAccountAudience
  'connectors.values.securityPki.applicationUri': 'urn:microsoft.com:aio:opc:ua:broker:${AIO_EXTENSION_SUFFIX}'
  'connectors.values.securityPki.subjectName': 'CN=aio-opc-opcuabroker-${AIO_EXTENSION_SUFFIX}'
  'connectors.values.gdsManager.enabled': 'false'
  // This release ships the schema registry, not the edge registry, so keep the connector's
  // EdgeRegistryPreview flag off. The supervisor injects
  // "aioconnectors_FeatureManagement__EdgeRegistryPreview=true" whenever preview features are
  // enabled, because it turns every FeatureManagement flag on as a group. Both prefixes are set
  // on purpose: the connector's configuration builder reads them in an order that differs between
  // branches (1.5.x reads "opcuabroker_" last, main reads "aioconnectors_" last after PR 17245914),
  // so pinning only one prefix silently stops working when that order flips. The supervisor appends
  // these entries after its own feature flags, so the duplicate "aioconnectors_" name resolves to
  // this value. Mirrors the connectors block of AioExtension/helm/aio/values.yaml, which only
  // reaches a cluster once an extension built from it is pinned above.
  'connectors.values.opcUaConnector.environment[0].name': 'opcuabroker_FeatureManagement__EdgeRegistryPreview'
  'connectors.values.opcUaConnector.environment[0].value': 'false'
  'connectors.values.opcUaConnector.environment[1].name': 'aioconnectors_FeatureManagement__EdgeRegistryPreview'
  'connectors.values.opcUaConnector.environment[1].value': 'false'

  'dataFlows.values.tinyKube.mqttBroker.hostName': MQTT_SETTINGS.brokerListenerHost
  'dataFlows.values.tinyKube.mqttBroker.port': MQTT_SETTINGS.brokerListenerPort
  'dataFlows.values.tinyKube.mqttBroker.authentication.serviceAccountTokenAudience': MQTT_SETTINGS.serviceAccountAudience
  'dataFlows.values.wasmGraphController.mqttBroker.caCertConfigMapRef': TRUST_CONFIG_MAP
  'dataFlows.values.wasmGraphController.mqttBroker.caCertFileName': TRUST_CONFIG_MAP_KEY

  'observability.metrics.enabled': '${advancedConfig.?observability.?enabled ?? false}'
  'observability.metrics.openTelemetryCollectorAddress': advancedConfig.?observability.?enabled ?? false
    ? '${advancedConfig.?observability.?otelCollectorAddress}'
    : ''

  trustSource: trustConfig.source
  'trustBundleSettings.issuer.name': ISSUER_NAME
  'trustBundleSettings.issuer.kind': trustConfig.?settings.?issuerKind ?? ''
  'trustBundleSettings.configMap.name': trustConfig.?settings.?configMapName ?? ''
  'trustBundleSettings.configMap.key': trustConfig.?settings.?configMapKey ?? ''

  'schemaRegistry.values.mqttBroker.host': 'mqtts://${MQTT_SETTINGS.brokerListenerHost}:${MQTT_SETTINGS.brokerListenerPort}'
  'schemaRegistry.values.mqttBroker.serviceAccountTokenAudience': MQTT_SETTINGS.serviceAccountAudience
}

resource aioExtension 'Microsoft.KubernetesConfiguration/extensions@2023-05-01' = {
  scope: cluster
  name: 'azure-iot-operations-${AIO_EXTENSION_SUFFIX}'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    extensionType: 'microsoft.iotoperations'
    version: advancedConfig.?aio.?version ?? DEFAULT_VERSIONS.iotOperations
    releaseTrain: advancedConfig.?aio.?train ?? DEFAULT_TRAINS.iotOperations
    autoUpgradeMinorVersion: false
    scope: AIO_EXTENSION_SCOPE
    configurationSettings: union(
      defaultAioConfigurationSettings,
      IS_FAIRFAX ? FAIRFAX_AIO_CONFIGURATION_SETTINGS : {},
      advancedConfig.?aio.?configurationSettingsOverride ?? {}
    )
  }
}

/*****************************************************************************/
/*            Azure Arc Custom Location and Resource Sync Rules.             */
/*****************************************************************************/

resource customLocation 'Microsoft.ExtendedLocation/customLocations@2021-08-31-preview' = {
  name: customLocationName ?? 'location-${HASH}'
  location: clusterLocation
  properties: {
    hostResourceId: cluster.id
    namespace: clusterNamespace
    displayName: customLocationName ?? 'location-${HASH}'
    clusterExtensionIds: [...clExtensionIds, aioExtension.id]
  }
}

var extendedLocation = {
  name: customLocation.id
  type: 'CustomLocation'
}

/*****************************************************************************/
/*     Deployment of Helm Charts and CRs to run on Arc-enabled cluster.      */
/*****************************************************************************/

resource aioInstance 'Microsoft.IoTOperations/instances@2026-10-01' = {
  name: aioInstanceName ?? 'aio-${HASH}'
  location: clusterLocation
  extendedLocation: extendedLocation
  identity: utils.buildIdentity([userAssignedIdentity])
  // sku stays null unless set; the generic envelope type flags that as BCP321
  #disable-next-line BCP321
  sku: sku != null ? { name: sku! } : null
  properties: {
    description: 'An AIO instance.'
    schemaRegistryRef: {
      resourceId: schemaRegistryId
    }
    features: features
    adrNamespaceRef: !empty(adrNamespaceId)
      ? {
          resourceId: adrNamespaceId!
        }
      : null
  }
}

/*****************************************************************************/
/*                             Broker Resources.                             */
/*****************************************************************************/

resource broker 'Microsoft.IoTOperations/instances/brokers@2026-10-01' = {
  parent: aioInstance
  name: 'default'
  extendedLocation: extendedLocation
  properties: {
    memoryProfile: BROKER_CONFIG.memoryProfile
    generateResourceLimits: {
      cpu: 'Disabled'
    }
    cardinality: {
      backendChain: {
        partitions: BROKER_CONFIG.backendPartitions
        workers: BROKER_CONFIG.backendWorkers
        redundancyFactor: BROKER_CONFIG.backendRedundancyFactor
      }
      frontend: {
        replicas: BROKER_CONFIG.frontendReplicas
        workers: BROKER_CONFIG.frontendWorkers
      }
    }
    persistence: BROKER_CONFIG.?persistence
    diagnostics: BROKER_CONFIG.?diagnostics
  }
}

resource brokerAuthn 'Microsoft.IoTOperations/instances/brokers/authentications@2026-10-01' = {
  parent: broker
  name: 'default'
  extendedLocation: extendedLocation
  properties: {
    authenticationMethods: [
      {
        method: 'ServiceAccountToken'
        serviceAccountTokenSettings: {
          audiences: [
            MQTT_SETTINGS.serviceAccountAudience
          ]
        }
      }
    ]
  }
}

resource brokerListener 'Microsoft.IoTOperations/instances/brokers/listeners@2026-10-01' = {
  parent: broker
  name: 'default'
  extendedLocation: extendedLocation
  properties: {
    serviceType: BROKER_CONFIG.serviceType
    serviceName: MQTT_SETTINGS.brokerListenerServiceName
    ports: [
      {
        authenticationRef: brokerAuthn.name
        port: MQTT_SETTINGS.brokerListenerPort
        tls: {
          mode: 'Automatic'
          certManagerCertificateSpec: {
            issuerRef: {
              name: ISSUER_NAME
              kind: customerManagedTrust ? trustConfig.settings.issuerKind : 'ClusterIssuer'
              group: 'cert-manager.io'
            }
          }
        }
      }
    ]
  }
}

/*****************************************************************************/
/*                             Dataflow Resources.                           */
/*****************************************************************************/

resource dataflowProfile 'Microsoft.IoTOperations/instances/dataflowProfiles@2026-10-01' = {
  parent: aioInstance
  name: 'default'
  dependsOn: [
    broker
  ]
  extendedLocation: extendedLocation
  properties: {
    instanceCount: defaultDataflowInstanceCount
  }
}

resource dataflowEndpoint 'Microsoft.IoTOperations/instances/dataflowEndpoints@2026-10-01' = {
  parent: aioInstance
  name: 'default'
  extendedLocation: extendedLocation
  properties: {
    endpointType: 'Mqtt'
    mqttSettings: {
      host: '${MQTT_SETTINGS.brokerListenerHost}:${MQTT_SETTINGS.brokerListenerPort}'
      authentication: {
        method: 'ServiceAccountToken'
        serviceAccountTokenSettings: {
          audience: MQTT_SETTINGS.serviceAccountAudience
        }
      }
      tls: {
        mode: 'Enabled'
        trustedCaCertificateConfigMapRef: TRUST_CONFIG_MAP
      }
    }
  }
}

resource artifactRegistryEndpoint 'Microsoft.IoTOperations/instances/registryEndpoints@2026-10-01' = {
  parent: aioInstance
  name: 'default'
  extendedLocation: extendedLocation
  properties: {
    host: 'mcr.microsoft.com'
    authentication: {
      method: 'Anonymous'
      anonymousSettings: {}
    }
  }
}

/*****************************************************************************/
/*                          Connector Templates.                             */
/*****************************************************************************/

// The OPC UA connector is supervisor-managed: the AIO extension maps this template
// to a ConnectorTemplate CR labelled 'aio-opc-supervisor', and the OPC UA supervisor
// (deployed by the connectors extension) creates the actual connector pods on demand.
// Per the connector metadata (AzureIoTOperationsOPCUAConnector), the connector image is
// the supervisor image, not the opcua-connector image.
//
// The name MUST start with 'azureiotoperationsconnectorforopcua-' so the OPC UA
// supervisor adopts this template. The supervisor only reconciles ConnectorTemplate CRs
// whose name matches that prefix (V1ConnectorTemplate.DefaultNamePrefix in the OPC UA
// connector repo); otherwise it never writes back status.provisioningStatus=Succeeded
// and the ARM akriConnectorTemplates operation hangs until the deployment times out.
// A per-instance suffix mirrors the supervisor's generated name (e.g. '-e5c0').
var opcUaConnectorTemplateName = 'azureiotoperationsconnectorforopcua-${substring(uniqueString(aioInstance.id), 0, 4)}'

resource opcUaConnectorTemplate 'Microsoft.IoTOperations/instances/akriConnectorTemplates@2026-10-01' = {
  parent: aioInstance
  name: opcUaConnectorTemplateName
  extendedLocation: extendedLocation
  properties: {
    connectorMetadataRef: 'mcr.microsoft.com/azureiotoperations/aio-connectors/opcua-metadata:${OPCUA_CONNECTOR_VERSION}'
    aioMetadata: {
      aioMinVersion: '1.2.100'
    }
    runtimeConfiguration: {
      runtimeConfigurationType: 'ManagedConfiguration'
      managedConfigurationSettings: {
        managedConfigurationType: 'ImageConfiguration'
        imageConfigurationSettings: {
          registrySettings: {
            registrySettingsType: 'ContainerRegistry'
            containerRegistrySettings: {
              registry: 'mcr.microsoft.com'
            }
          }
          imageName: 'azureiotoperations/aio-connectors/supervisor'
          tagDigestSettings: {
            tagDigestType: 'Tag'
            tag: OPCUA_CONNECTOR_VERSION
          }
        }
      }
    }
    deviceInboundEndpointTypes: [
      {
        endpointType: 'Microsoft.OpcUa'
      }
      {
        endpointType: 'Microsoft.OpcUa.WoT'
      }
    ]
  }
}

/*****************************************************************************/
/*                          Deployment Outputs                               */
/*****************************************************************************/

output aioExtension object = {
  name: aioExtension.name
  id: aioExtension.id
  version: aioExtension.properties.version
  releaseTrain: aioExtension.properties.releaseTrain
  config: {
    trustConfig: trustConfig
  }
  identityPrincipalId: aioExtension.identity.principalId
}

output aio object = {
  name: aioInstance.name
  broker: {
    name: broker.name
    listener: brokerListener.name
    authn: brokerAuthn.name
    settings: { ...BROKER_CONFIG, ...MQTT_SETTINGS }
  }
}

output customLocation object = {
  id: customLocation.id
  name: customLocation.name
}

output location string = clusterLocation
