@IsTest
private class OrderProjectionServiceTest {
    @IsTest
    static void project_newAccount_namesShellFromFriendlyId() {
        Id accountId = OrderProjectionService.projectAccount(
            'acct_new_shell',
            'AC-260914-017-2231',
            'Northwind Plan Sponsor LLC',
            'active'
        );

        Account row = [
            SELECT Name, Orders_Account_Name__c
            FROM Account
            WHERE Id = :accountId
        ];
        Assert.areEqual('AC-260914-017-2231', row.Name);
        Assert.areEqual('Northwind Plan Sponsor LLC', row.Orders_Account_Name__c);
    }

    @IsTest
    static void project_existingAccount_keepsCrmName() {
        insert new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_8f3c2a');

        OrderProjectionService.projectAccount(
            'acct_8f3c2a',
            'AC-260914-017-2231',
            'Northwind Plan Sponsor LLC',
            'active'
        );

        Account row = [
            SELECT Name, Orders_Account_Name__c
            FROM Account
            WHERE Orders_Account_Id__c = 'acct_8f3c2a'
        ];
        Assert.areEqual('CRM Name', row.Name);
        Assert.areEqual('Northwind Plan Sponsor LLC', row.Orders_Account_Name__c);
    }

    @IsTest
    static void project_order_upsertsOnExternalId() {
        Id accountId = OrderProjectionService.projectAccount(
            'acct_project_order',
            'AC-260914-017-2231',
            'Northwind Plan Sponsor LLC',
            'active'
        );
        Datetime firstOccurredAt = Datetime.newInstanceGmt(2026, 10, 10, 10, 0, 0);
        Datetime secondOccurredAt = Datetime.newInstanceGmt(2026, 10, 12, 14, 3, 11);
        OrderProjectionService.projectOrder(
            accountId,
            'ord_77d1e9',
            'OR-261001-017-2231',
            'inProgress',
            firstOccurredAt,
            'evt_project_first',
            'p_4411',
            10,
            'USD',
            'Pending',
            firstOccurredAt
        );
        OrderProjectionService.projectOrder(
            accountId,
            'ord_77d1e9',
            'OR-261001-017-2231',
            'sent',
            secondOccurredAt,
            'evt_project_second',
            'p_4411',
            1250.00,
            'USD',
            'Complete',
            secondOccurredAt
        );

        List<Order__c> orders = [
            SELECT Status__c, Account__c
            FROM Order__c
            WHERE Orders_Order_Id__c = 'ord_77d1e9'
        ];
        Assert.areEqual(1, orders.size());
        Assert.areEqual('sent', orders[0].Status__c);
        Assert.areEqual(accountId, orders[0].Account__c);
    }
}
