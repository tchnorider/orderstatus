public inherited sharing class OrderSecret {
    public static String hmacKey() {
        Order_Settings__mdt settings = Order_Settings__mdt.getInstance('Default');
        return settings == null ? null : settings.Secret__c;
    }
}
