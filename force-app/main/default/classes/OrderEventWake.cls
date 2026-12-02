public inherited sharing class OrderEventWake {
    public static void enqueueFrom(List<Order_Event_Received__e> events) {
        Set<String> orderIds = new Set<String>();
        for (Order_Event_Received__e event : events) {
            if (String.isNotBlank(event.Order_External_Id__c)) {
                orderIds.add(event.Order_External_Id__c);
            }
        }
        if (orderIds.isEmpty()) {
            return;
        }
        Integer running = [
            SELECT COUNT()
            FROM AsyncApexJob
            WHERE ApexClass.Name = 'OrderEventDrainer'
            AND Status IN ('Holding', 'Queued', 'Preparing', 'Processing')
        ];
        if (running == 0) {
            System.enqueueJob(new OrderEventDrainer(orderIds));
        }
    }
}
