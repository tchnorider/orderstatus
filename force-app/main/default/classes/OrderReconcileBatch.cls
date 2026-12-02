public with sharing class OrderReconcileBatch implements Database.Batchable<String>, Database.AllowsCallouts, Schedulable {
    public void execute(SchedulableContext context) {
        Database.executeBatch(new OrderReconcileBatch(), 1);
    }

    public Iterable<String> start(Database.BatchableContext context) {
        Set<String> accountIds = new Set<String>();
        for (Order_Event__c row : [
            SELECT Account_External_Id__c
            FROM Order_Event__c
            WHERE CreatedDate = LAST_N_DAYS:7 AND Account_External_Id__c != null
            WITH USER_MODE
        ]) {
            accountIds.add(row.Account_External_Id__c);
        }
        return new List<String>(accountIds);
    }

    public void execute(Database.BatchableContext context, List<String> accountIds) {
        for (String accountId : accountIds) {
            try {
                applyAccount(accountId);
            } catch (OrdersClient.RetryException ex) {
                continue;
            }
        }
    }

    public void finish(Database.BatchableContext context) {
    }

    @TestVisible
    private static void applyAccount(String accountId) {
        List<OrdersClient.OrderView> headers = OrdersClient.getAllAccountOrders(accountId);
        Set<String> orderIds = new Set<String>();
        for (OrdersClient.OrderView header : headers) {
            if (String.isNotBlank(header.id)) {
                orderIds.add(header.id);
            }
        }
        Map<String, Order__c> currentById = new Map<String, Order__c>();
        for (Order__c row : [
            SELECT Orders_Order_Id__c, Status__c, Applied_Event_Id__c, Participant_Ref__c
            FROM Order__c
            WHERE Orders_Order_Id__c IN :orderIds
            WITH USER_MODE
        ]) {
            currentById.put(row.Orders_Order_Id__c, row);
        }
        Id accountRecordId = accountRecord(accountId);
        for (OrdersClient.OrderView header : headers) {
            Order__c current = currentById.get(header.id);
            String currentStatus = current == null ? null : current.Status__c;
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(currentStatus, header.status);
            if (decision.disposition != OrderStatusMachine.Disposition.Apply) {
                continue;
            }
            String participant = header.participantRef;
            if (participant == null && current != null) {
                participant = current.Participant_Ref__c;
            }
            OrderProjectionService.projectOrder(
                accountRecordId,
                header.id,
                header.friendlyId,
                decision.status,
                header.updatedAt,
                current == null ? null : current.Applied_Event_Id__c,
                participant,
                header.amount,
                header.currencyCode,
                'Complete',
                header.updatedAt
            );
        }
    }

    private static Id accountRecord(String accountId) {
        List<Account> existing = [
            SELECT Id
            FROM Account
            WHERE Orders_Account_Id__c = :accountId
            WITH USER_MODE
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        return OrderProjectionService.projectAccount(accountId, accountId, null, null);
    }
}
