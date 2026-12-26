# TransactionFieldChangeDTO


## Properties

Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**field** | **str** |  | [optional] 
**before** | **str** |  | [optional] 
**after** | **str** |  | [optional] 

## Example

```python
from tracko_sdk.models.transaction_field_change_dto import TransactionFieldChangeDTO

# TODO update the JSON string below
json = "{}"
# create an instance of TransactionFieldChangeDTO from a JSON string
transaction_field_change_dto_instance = TransactionFieldChangeDTO.from_json(json)
# print the JSON string representation of the object
print(TransactionFieldChangeDTO.to_json())

# convert the object into a dict
transaction_field_change_dto_dict = transaction_field_change_dto_instance.to_dict()
# create an instance of TransactionFieldChangeDTO from a dict
transaction_field_change_dto_form_dict = transaction_field_change_dto.from_dict(transaction_field_change_dto_dict)
```
[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


