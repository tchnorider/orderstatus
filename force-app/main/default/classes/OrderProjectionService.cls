public with sharing class OrderProjectionService {
    public static Id projectAccount(String accountId, String friendlyId, String ordersName, String ordersStatus) {
        List<Account> existing = [
            SELECT Id
            FROM Account
            WHERE Orders_Account_Id__c = :accountId
            LIMIT 1
        ];
        if (existing.isEmpty()) {
            Account shell = new Account(
                Name = friendlyId,
                Orders_Account_Id__c = accountId,
                Orders_Friendly_Id__c = friendlyId,
                Orders_Account_Name__c = ordersName,
                Orders_Status__c = ordersStatus
            );
            insert shell;
            return shell.Id;
        }
        Account row = existing[0];
        row.Orders_Friendly_Id__c = friendlyId;
        row.Orders_Account_Name__c = ordersName;
        row.Orders_Status__c = ordersStatus;
        update row;
        return row.Id;
    }

    public static Id projectOrder(
        Id accountId,
        String orderId,
        String friendlyId,
        String status,
        Datetime occurredAt,
        String appliedEventId,
        String participant,
        Decimal amount,
        String currencyCode,
        String enrichmentStatus,
        Datetime ordersUpdatedAt
    ) {
        Order__c row = new Order__c(
            Account__c = accountId,
            Orders_Order_Id__c = orderId,
            Friendly_Id__c = friendlyId,
            Status__c = status,
            Status_Occurred_At__c = occurredAt,
            Applied_Event_Id__c = appliedEventId,
            Participant_Ref__c = participant,
            Amount__c = amount,
            Currency_Code__c = currencyCode,
            Enrichment_Status__c = enrichmentStatus,
            Orders_Updated_At__c = ordersUpdatedAt
        );
        upsert row Orders_Order_Id__c;
        return row.Id;
    }
}
