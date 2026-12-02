public with sharing class OrderEventPurgeBatch implements Database.Batchable<SObject>, Schedulable {
    @TestVisible
    private static Datetime cutoffOverride;

    public void execute(SchedulableContext context) {
        Database.executeBatch(new OrderEventPurgeBatch(), 200);
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        Datetime cutoff = cutoffOverride == null ? Datetime.now().addDays(-90) : cutoffOverride;
        return Database.getQueryLocator(
            [
                SELECT Id
                FROM Order_Event__c
                WHERE
                    Processing_Status__c IN ('Applied', 'Ignored')
                    AND (Processed_At__c < :cutoff OR (Processed_At__c = null AND CreatedDate < :cutoff))
                WITH USER_MODE
            ]
        );
    }

    public void execute(Database.BatchableContext context, List<Order_Event__c> scope) {
        Database.delete(scope, AccessLevel.USER_MODE);
    }

    public void finish(Database.BatchableContext context) {
    }
}
