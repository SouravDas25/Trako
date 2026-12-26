# UserIdentityRequest


## Properties

Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**subject** | **str** |  | 

## Example

```python
from tracko_sdk.models.user_identity_request import UserIdentityRequest

# TODO update the JSON string below
json = "{}"
# create an instance of UserIdentityRequest from a JSON string
user_identity_request_instance = UserIdentityRequest.from_json(json)
# print the JSON string representation of the object
print(UserIdentityRequest.to_json())

# convert the object into a dict
user_identity_request_dict = user_identity_request_instance.to_dict()
# create an instance of UserIdentityRequest from a dict
user_identity_request_form_dict = user_identity_request.from_dict(user_identity_request_dict)
```
[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


