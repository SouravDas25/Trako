# LinkIdentity200Response


## Properties

Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**result** | **str** | User ID | [optional] 
**message** | **str** | Human-readable status message | [optional] 

## Example

```python
from tracko_sdk.models.link_identity200_response import LinkIdentity200Response

# TODO update the JSON string below
json = "{}"
# create an instance of LinkIdentity200Response from a JSON string
link_identity200_response_instance = LinkIdentity200Response.from_json(json)
# print the JSON string representation of the object
print(LinkIdentity200Response.to_json())

# convert the object into a dict
link_identity200_response_dict = link_identity200_response_instance.to_dict()
# create an instance of LinkIdentity200Response from a dict
link_identity200_response_form_dict = link_identity200_response.from_dict(link_identity200_response_dict)
```
[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


