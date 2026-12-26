# AuthConfigResponse

How a client can log in

## Properties

Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**local_login_enabled** | **bool** | Whether POST /api/login and POST /api/oauth/token work | [optional] 
**external** | [**ExternalAuthServer**](ExternalAuthServer.md) |  | [optional] 

## Example

```python
from tracko_sdk.models.auth_config_response import AuthConfigResponse

# TODO update the JSON string below
json = "{}"
# create an instance of AuthConfigResponse from a JSON string
auth_config_response_instance = AuthConfigResponse.from_json(json)
# print the JSON string representation of the object
print(AuthConfigResponse.to_json())

# convert the object into a dict
auth_config_response_dict = auth_config_response_instance.to_dict()
# create an instance of AuthConfigResponse from a dict
auth_config_response_form_dict = auth_config_response.from_dict(auth_config_response_dict)
```
[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


