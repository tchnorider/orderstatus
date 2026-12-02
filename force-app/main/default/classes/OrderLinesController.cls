public with sharing class OrderLinesController {
    public class Line {
        @AuraEnabled
        public String id;
        @AuraEnabled
        public String lineType;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Decimal amount;
        @AuraEnabled
        public String currencyCode;
    }

    @AuraEnabled
    public static List<Line> getLines(Id orderId) {
        Order__c order;
        try {
            order = [
                SELECT Orders_Order_Id__c
                FROM Order__c
                WHERE Id = :orderId
                WITH USER_MODE
            ];
        } catch (Exception ex) {
            AuraHandledException denied = new AuraHandledException('Orders could not be read.');
            denied.setMessage('Orders could not be read.');
            throw denied;
        }
        OrdersClient.OrderView view = OrdersClient.getOrder(order.Orders_Order_Id__c);
        List<Line> lines = new List<Line>();
        if (view.lines == null) {
            return lines;
        }
        for (OrdersClient.LineView source : view.lines) {
            Line line = new Line();
            line.id = source.id;
            line.lineType = source.type;
            line.status = source.status;
            line.amount = source.amount;
            line.currencyCode = source.currencyCode;
            lines.add(line);
        }
        return lines;
    }
}
