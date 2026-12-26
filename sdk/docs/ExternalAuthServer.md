# ExternalAuthServer

External auth server, or null when none is configured

## Properties

Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**issuer** | **str** |  | [optional] 
**client_id** | **str** |  | [optional] 
**resource** | **str** | Value to send as the RFC 8707 resource parameter | [optional] 
**scopes** | **List[str]** |  | [optional] 

## Example

```python
from tracko_sdk.models.external_auth_server import ExternalAuthServer

# TODO update the JSON string below
json = "{}"
# create an instance of ExternalAuthServer from a JSON string
external_auth_server_instance = ExternalAuthServer.from_json(json)
# print the JSON string representation of the object
print(ExternalAuthServer.to_json())

# convert the object into a dict
external_auth_server_dict = external_auth_server_instance.to_dict()
# create an instance of ExternalAuthServer from a dict
external_auth_server_form_dict = external_auth_server.from_dict(external_auth_server_dict)
```
[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


