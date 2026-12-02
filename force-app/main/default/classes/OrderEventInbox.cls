public with sharing class OrderEventInbox {
    public class InsertResult {
        public Id recordId;
        public Boolean duplicate;
        public String status;
    }

    public static InsertResult insertOnce(OrderEventParser.Parsed event, String rawBody) {
        return insertOnce(new List<OrderEventParser.Parsed>{ event }, new List<String>{ rawBody })[0];
    }

    public static List<InsertResult> insertOnce(List<OrderEventParser.Parsed> events, List<String> rawBodies) {
        List<Order_Event__c> rows = new List<Order_Event__c>();
        for (Integer index = 0; index < events.size(); index++) {
            rows.add(toRow(events[index], rawBodies[index]));
        }
        Database.SaveResult[] saves = Database.insert(rows, false, AccessLevel.USER_MODE);
        List<InsertResult> results = new List<InsertResult>();
        Set<String> duplicateEventIds = new Set<String>();
        for (Integer index = 0; index < saves.size(); index++) {
            InsertResult result = new InsertResult();
            result.duplicate = false;
            if (saves[index].isSuccess()) {
                result.recordId = saves[index].getId();
                result.status = 'Received';
            } else if (isDuplicate(saves[index])) {
                result.duplicate = true;
                duplicateEventIds.add(events[index].eventId);
            }
            results.add(result);
        }
        if (!duplicateEventIds.isEmpty()) {
            Map<String, Order_Event__c> existingByEventId = new Map<String, Order_Event__c>();
            for (Order_Event__c existing : [
                SELECT Id, Event_Id__c, Processing_Status__c
                FROM Order_Event__c
                WHERE Event_Id__c IN :duplicateEventIds
                WITH USER_MODE
            ]) {
                existingByEventId.put(existing.Event_Id__c, existing);
            }
            for (Integer index = 0; index < results.size(); index++) {
                if (results[index].duplicate != true) {
                    continue;
                }
                Order_Event__c existing = existingByEventId.get(events[index].eventId);
                if (existing != null) {
                    results[index].recordId = existing.Id;
                    results[index].status = existing.Processing_Status__c;
                }
            }
        }
        return results;
    }

    private static Order_Event__c toRow(OrderEventParser.Parsed event, String rawBody) {
        return new Order_Event__c(
            Event_Id__c = event.eventId,
            Type__c = event.type,
            Occurred_At__c = event.occurredAt,
            Order_External_Id__c = event.orderId,
            Account_External_Id__c = event.accountId,
            Order_Friendly_Id__c = event.orderFriendlyId,
            Account_Friendly_Id__c = event.accountFriendlyId,
            Subscription_Id__c = event.subscriptionId,
            Raw_Body__c = rawBody,
            Processing_Status__c = 'Received',
            Attempt_Count__c = 0
        );
    }

    private static Boolean isDuplicate(Database.SaveResult save) {
        for (Database.Error error : save.getErrors()) {
            if (error.getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                return true;
            }
        }
        return false;
    }
}
