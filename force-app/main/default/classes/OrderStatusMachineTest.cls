@IsTest(IsParallel=true)
private class OrderStatusMachineTest {
    @IsTest
    static void decide_noOrder_inProgressThroughCleared_creates() {
        List<String> incomingStatuses = new List<String>{
            'inProgress',
            'waitingForParticipant',
            'sent',
            'cleared'
        };
        for (String incomingStatus : incomingStatuses) {
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(null, incomingStatus);
            Assert.areEqual(OrderStatusMachine.Disposition.Apply, decision.disposition);
            Assert.areEqual(incomingStatus, decision.status);
        }
    }

    @IsTest
    static void decide_noOrder_returned_waits() {
        OrderStatusMachine.Decision decision = OrderStatusMachine.decide(null, 'returned');
        Assert.areEqual(OrderStatusMachine.Disposition.Wait, decision.disposition);
        Assert.isNull(decision.status);
    }

    @IsTest
    static void decide_firstEventCleared_creates() {
        OrderStatusMachine.Decision decision = OrderStatusMachine.decide(null, 'cleared');
        Assert.areEqual(OrderStatusMachine.Disposition.Apply, decision.disposition);
        Assert.areEqual('cleared', decision.status);
    }

    @IsTest
    static void decide_forward_applies() {
        String currentStatus;
        List<String> incomingStatuses = new List<String>{
            'inProgress',
            'waitingForParticipant',
            'sent',
            'cleared'
        };
        for (String incomingStatus : incomingStatuses) {
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(currentStatus, incomingStatus);
            Assert.areEqual(OrderStatusMachine.Disposition.Apply, decision.disposition);
            Assert.areEqual(incomingStatus, decision.status);
            currentStatus = decision.status;
        }
    }

    @IsTest
    static void decide_backward_ignores() {
        OrderStatusMachine.Decision decision = OrderStatusMachine.decide('sent', 'inProgress');
        Assert.areEqual(OrderStatusMachine.Disposition.Ignore, decision.disposition);
        Assert.areEqual('sent', decision.status);
    }

    @IsTest
    static void decide_sameStatus_ignores() {
        OrderStatusMachine.Decision decision = OrderStatusMachine.decide('sent', 'sent');
        Assert.areEqual(OrderStatusMachine.Disposition.Ignore, decision.disposition);
        Assert.areEqual('sent', decision.status);
    }

    @IsTest
    static void decide_returnedFromSentOrCleared_applies() {
        for (String currentStatus : new List<String>{ 'sent', 'cleared' }) {
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(currentStatus, 'returned');
            Assert.areEqual(OrderStatusMachine.Disposition.Apply, decision.disposition);
            Assert.areEqual('returned', decision.status);
        }
    }

    @IsTest
    static void decide_returnedBeforeSent_waitsThenApplies() {
        String currentStatus = 'inProgress';
        OrderStatusMachine.Decision waiting = OrderStatusMachine.decide(currentStatus, 'returned');
        Assert.areEqual(OrderStatusMachine.Disposition.Wait, waiting.disposition);
        Assert.areEqual(currentStatus, waiting.status);

        currentStatus = 'sent';
        OrderStatusMachine.Decision applied = OrderStatusMachine.decide(currentStatus, 'returned');
        Assert.areEqual(OrderStatusMachine.Disposition.Apply, applied.disposition);
        Assert.areEqual('returned', applied.status);
    }

    @IsTest
    static void decide_fromReturned_ignores() {
        for (String incomingStatus : new List<String>{ 'sent', 'cleared', 'inProgress' }) {
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide('returned', incomingStatus);
            Assert.areEqual(OrderStatusMachine.Disposition.Ignore, decision.disposition);
            Assert.areEqual('returned', decision.status);
        }
    }
}
