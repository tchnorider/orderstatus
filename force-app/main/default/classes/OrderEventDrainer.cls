public inherited sharing class OrderEventDrainer implements Queueable, Database.AllowsCallouts {
    @TestVisible
    private static Boolean runChainedJobs = true;

    private Set<String> orderExternalIds;

    public OrderEventDrainer(Set<String> orderExternalIds) {
        this.orderExternalIds = orderExternalIds == null ? null : new Set<String>(orderExternalIds);
    }

    public void execute(QueueableContext context) {
        if (Test.isRunningTest() && !runChainedJobs) {
            return;
        }
        drain(orderExternalIds);
    }

    public static Set<String> drain(Set<String> orderExternalIds) {
        Order_Settings__mdt settings = Order_Settings__mdt.getInstance('Default');
        Integer chunkSize = settings == null || settings.Chunk_Size__c == null
            ? 10
            : settings.Chunk_Size__c.intValue();
        Integer maxAttempts = settings == null || settings.Max_Attempts__c == null
            ? 3
            : settings.Max_Attempts__c.intValue();
        List<String> ordered = new List<String>(resolve(orderExternalIds, chunkSize, maxAttempts));
        ordered.sort();
        List<String> chunk = new List<String>();
        Set<String> remaining = new Set<String>();
        for (Integer index = 0; index < ordered.size(); index++) {
            if (index < chunkSize) {
                chunk.add(ordered[index]);
            } else {
                remaining.add(ordered[index]);
            }
        }
        if (!chunk.isEmpty()) {
            applyChunk(new Set<String>(chunk));
        }
        if (!remaining.isEmpty()) {
            System.enqueueJob(new OrderEventDrainer(remaining));
        }
        return remaining;
    }

    private static Set<String> resolve(Set<String> orderExternalIds, Integer chunkSize, Integer maxAttempts) {
        if (orderExternalIds != null) {
            return new Set<String>(orderExternalIds);
        }
        Set<String> discovered = new Set<String>();
        for (Order_Event__c row : [
            SELECT Order_External_Id__c
            FROM Order_Event__c
            WHERE Processing_Status__c IN ('Received', 'Waiting', 'Failed')
            AND Attempt_Count__c < :maxAttempts
            AND (Next_Attempt_At__c = NULL OR Next_Attempt_At__c <= :Datetime.now())
            WITH USER_MODE
            ORDER BY Occurred_At__c, Event_Id__c
            LIMIT :chunkSize
        ]) {
            discovered.add(row.Order_External_Id__c);
        }
        return discovered;
    }

    private static void applyChunk(Set<String> chunkIds) {
        List<Order_Event__c> pending = [
            SELECT
                Id,
                Event_Id__c,
                Type__c,
                Occurred_At__c,
                Order_External_Id__c,
                Account_External_Id__c,
                Order_Friendly_Id__c,
                Account_Friendly_Id__c,
                Processing_Status__c,
                Attempt_Count__c
            FROM Order_Event__c
            WHERE Order_External_Id__c IN :chunkIds
            AND Processing_Status__c IN ('Received', 'Waiting', 'Failed')
            AND (Next_Attempt_At__c = NULL OR Next_Attempt_At__c <= :Datetime.now())
            WITH USER_MODE
            ORDER BY Occurred_At__c, Event_Id__c
        ];
        if (pending.isEmpty()) {
            return;
        }
        Map<String, List<Order_Event__c>> rowsByOrder = new Map<String, List<Order_Event__c>>();
        for (Order_Event__c row : pending) {
            if (!rowsByOrder.containsKey(row.Order_External_Id__c)) {
                rowsByOrder.put(row.Order_External_Id__c, new List<Order_Event__c>());
            }
            rowsByOrder.get(row.Order_External_Id__c).add(row);
        }
        Map<String, Order__c> existingByOrder = new Map<String, Order__c>();
        for (Order__c row : [
            SELECT Id, Orders_Order_Id__c, Amount__c, Account__r.Orders_Account_Name__c
            FROM Order__c
            WHERE Orders_Order_Id__c IN :rowsByOrder.keySet()
            WITH USER_MODE
        ]) {
            existingByOrder.put(row.Orders_Order_Id__c, row);
        }

        Map<String, Enrichment> enrichments = new Map<String, Enrichment>();
        Set<String> skipped = new Set<String>();
        List<Order_Event__c> toUpdate = new List<Order_Event__c>();
        for (String orderId : rowsByOrder.keySet()) {
            try {
                enrichments.put(orderId, fetch(orderId, rowsByOrder.get(orderId), existingByOrder.get(orderId)));
            } catch (OrdersClient.RetryException ex) {
                stamp(rowsByOrder.get(orderId), ex.retryAfterSeconds);
                toUpdate.addAll(rowsByOrder.get(orderId));
                skipped.add(orderId);
            }
        }

        Set<String> applying = new Set<String>(rowsByOrder.keySet());
        applying.removeAll(skipped);
        if (applying.isEmpty()) {
            Database.update(toUpdate, AccessLevel.USER_MODE);
            return;
        }

        Map<String, Order__c> lockedByOrder = new Map<String, Order__c>();
        for (Order__c row : [
            SELECT
                Id,
                Orders_Order_Id__c,
                Account__c,
                Friendly_Id__c,
                Status__c,
                Status_Occurred_At__c,
                Applied_Event_Id__c,
                Participant_Ref__c,
                Amount__c,
                Currency_Code__c,
                Enrichment_Status__c,
                Orders_Updated_At__c
            FROM Order__c
            WHERE Orders_Order_Id__c IN :applying
            WITH USER_MODE
            FOR UPDATE
        ]) {
            lockedByOrder.put(row.Orders_Order_Id__c, row);
        }
        List<Order_Event__c> lockedRows = [
            SELECT
                Id,
                Event_Id__c,
                Type__c,
                Occurred_At__c,
                Order_External_Id__c,
                Account_External_Id__c,
                Order_Friendly_Id__c,
                Account_Friendly_Id__c,
                Processing_Status__c,
                Attempt_Count__c
            FROM Order_Event__c
            WHERE Order_External_Id__c IN :applying
            AND Processing_Status__c IN ('Received', 'Waiting', 'Failed')
            AND (Next_Attempt_At__c = NULL OR Next_Attempt_At__c <= :Datetime.now())
            WITH USER_MODE
            ORDER BY Occurred_At__c, Event_Id__c
        ];
        Map<String, List<Order_Event__c>> lockedByExternalId = new Map<String, List<Order_Event__c>>();
        for (Order_Event__c row : lockedRows) {
            if (!lockedByExternalId.containsKey(row.Order_External_Id__c)) {
                lockedByExternalId.put(row.Order_External_Id__c, new List<Order_Event__c>());
            }
            lockedByExternalId.get(row.Order_External_Id__c).add(row);
        }

        List<Order__c> ordersToUpsert = new List<Order__c>();
        Map<String, String> accountKeyByOrder = new Map<String, String>();
        Map<String, AccountPlan> accounts = new Map<String, AccountPlan>();
        Datetime processedAt = Datetime.now();
        for (String orderId : lockedByExternalId.keySet()) {
            ApplyResult result = applyRows(
                orderId,
                lockedByOrder.get(orderId),
                lockedByExternalId.get(orderId),
                enrichments.get(orderId),
                processedAt
            );
            toUpdate.addAll(result.rows);
            if (result.order != null) {
                ordersToUpsert.add(result.order);
                accountKeyByOrder.put(orderId, result.accountExternalId);
                accounts.put(result.accountExternalId, result.account);
            }
        }

        Map<String, Id> salesforceAccountIds = linkAccounts(accounts);
        for (Order__c order : ordersToUpsert) {
            if (order.Account__c == null) {
                order.Account__c = salesforceAccountIds.get(accountKeyByOrder.get(order.Orders_Order_Id__c));
            }
        }
        if (!ordersToUpsert.isEmpty()) {
            Database.upsert(ordersToUpsert, Order__c.Orders_Order_Id__c, true, AccessLevel.USER_MODE);
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, AccessLevel.USER_MODE);
        }
    }

    private static Enrichment fetch(String orderId, List<Order_Event__c> rows, Order__c existing) {
        Boolean amountMissing = existing == null || existing.Amount__c == null;
        Boolean accountNameMissing = existing == null
            || existing.Account__r == null
            || String.isBlank(existing.Account__r.Orders_Account_Name__c);
        if (!amountMissing && !accountNameMissing) {
            return null;
        }
        OrdersClient.OrderView orderView = OrdersClient.getOrder(orderId);
        OrdersClient.AccountView accountView;
        if (accountNameMissing) {
            String accountId = firstNonBlank(
                orderView == null ? null : orderView.accountId,
                rows.isEmpty() ? null : rows[0].Account_External_Id__c
            );
            accountView = OrdersClient.getAccount(accountId);
        }
        return new Enrichment(orderView, accountView);
    }

    private static ApplyResult applyRows(
        String orderId,
        Order__c order,
        List<Order_Event__c> rows,
        Enrichment enrichment,
        Datetime processedAt
    ) {
        ApplyResult result = new ApplyResult();
        result.rows = rows;
        List<Order_Event__c> waitingReturned = new List<Order_Event__c>();
        Boolean applied = false;
        for (Order_Event__c row : rows) {
            String incoming = statusOf(row.Type__c);
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(
                order == null ? null : order.Status__c,
                incoming
            );
            if (decision.disposition == OrderStatusMachine.Disposition.Apply) {
                order = ensureOrder(order, orderId);
                order.Status__c = decision.status;
                order.Status_Occurred_At__c = row.Occurred_At__c;
                order.Applied_Event_Id__c = row.Event_Id__c;
                copyEnrichment(order, enrichment, row);
                row.Processing_Status__c = 'Applied';
                row.Processed_At__c = processedAt;
                applied = true;
                if (order.Status__c == 'sent' || order.Status__c == 'cleared') {
                    unlockReturned(waitingReturned, order, processedAt);
                }
            } else if (decision.disposition == OrderStatusMachine.Disposition.Wait) {
                row.Processing_Status__c = 'Waiting';
                if (incoming == 'returned') {
                    waitingReturned.add(row);
                }
            } else {
                row.Processing_Status__c = 'Ignored';
                row.Processed_At__c = processedAt;
            }
        }
        if (applied && order != null) {
            result.order = order;
            Boolean refreshAccount = enrichment != null && enrichment.accountView != null && enrichment.accountView.found == true;
            if (order.Account__c == null || refreshAccount) {
                result.accountExternalId = accountExternalId(enrichment, rows);
                result.account = accountPlan(enrichment, rows, result.accountExternalId);
            }
        }
        return result;
    }

    private static void unlockReturned(List<Order_Event__c> waitingReturned, Order__c order, Datetime processedAt) {
        List<Order_Event__c> stillWaiting = new List<Order_Event__c>();
        for (Order_Event__c waiting : waitingReturned) {
            OrderStatusMachine.Decision decision = OrderStatusMachine.decide(order.Status__c, 'returned');
            if (decision.disposition == OrderStatusMachine.Disposition.Apply) {
                order.Status__c = decision.status;
                order.Status_Occurred_At__c = waiting.Occurred_At__c;
                order.Applied_Event_Id__c = waiting.Event_Id__c;
                waiting.Processing_Status__c = 'Applied';
                waiting.Processed_At__c = processedAt;
            } else if (decision.disposition == OrderStatusMachine.Disposition.Ignore) {
                waiting.Processing_Status__c = 'Ignored';
                waiting.Processed_At__c = processedAt;
            } else {
                stillWaiting.add(waiting);
            }
        }
        waitingReturned.clear();
        waitingReturned.addAll(stillWaiting);
    }

    private static Order__c ensureOrder(Order__c order, String orderId) {
        if (order != null) {
            return order;
        }
        return new Order__c(Orders_Order_Id__c = orderId);
    }

    private static void copyEnrichment(Order__c order, Enrichment enrichment, Order_Event__c row) {
        if (String.isBlank(order.Friendly_Id__c)) {
            order.Friendly_Id__c = row.Order_Friendly_Id__c;
        }
        if (enrichment == null || enrichment.orderView == null) {
            return;
        }
        if (enrichment.orderView.found == true) {
            order.Friendly_Id__c = firstNonBlank(enrichment.orderView.friendlyId, order.Friendly_Id__c);
            order.Participant_Ref__c = enrichment.orderView.participantRef;
            order.Amount__c = enrichment.orderView.amount;
            order.Currency_Code__c = enrichment.orderView.currencyCode;
            order.Orders_Updated_At__c = enrichment.orderView.updatedAt;
            order.Enrichment_Status__c = 'Complete';
        } else {
            order.Enrichment_Status__c = 'Not_Found';
        }
    }

    private static String accountExternalId(Enrichment enrichment, List<Order_Event__c> rows) {
        String fromView = enrichment == null || enrichment.accountView == null ? null : enrichment.accountView.id;
        String fromOrder = enrichment == null || enrichment.orderView == null ? null : enrichment.orderView.accountId;
        String fromEvent = rows.isEmpty() ? null : rows[0].Account_External_Id__c;
        return firstNonBlank(fromView, firstNonBlank(fromOrder, fromEvent));
    }

    private static AccountPlan accountPlan(Enrichment enrichment, List<Order_Event__c> rows, String externalId) {
        AccountPlan plan = new AccountPlan();
        plan.externalId = externalId;
        String eventFriendlyId = rows.isEmpty() ? null : rows[0].Account_Friendly_Id__c;
        if (enrichment != null && enrichment.accountView != null && enrichment.accountView.found == true) {
            plan.friendlyId = firstNonBlank(enrichment.accountView.friendlyId, eventFriendlyId);
            plan.ordersName = enrichment.accountView.name;
            plan.ordersStatus = enrichment.accountView.status;
        } else {
            plan.friendlyId = eventFriendlyId;
        }
        return plan;
    }

    private static Map<String, Id> linkAccounts(Map<String, AccountPlan> plans) {
        Map<String, Id> ids = new Map<String, Id>();
        for (String externalId : plans.keySet()) {
            if (String.isBlank(externalId)) {
                continue;
            }
            AccountPlan plan = plans.get(externalId);
            ids.put(
                externalId,
                OrderProjectionService.projectAccount(externalId, plan.friendlyId, plan.ordersName, plan.ordersStatus)
            );
        }
        return ids;
    }

    private static void stamp(List<Order_Event__c> rows, Integer retryAfterSeconds) {
        Integer delay = retryAfterSeconds == null ? 60 : retryAfterSeconds;
        Datetime nextAttempt = Datetime.now().addSeconds(delay);
        for (Order_Event__c row : rows) {
            Integer attempts = row.Attempt_Count__c == null ? 0 : row.Attempt_Count__c.intValue();
            row.Attempt_Count__c = attempts + 1;
            row.Next_Attempt_At__c = nextAttempt;
        }
    }

    private static String statusOf(String typeName) {
        if (typeName != null && typeName.startsWith('order.')) {
            return typeName.substring('order.'.length());
        }
        return typeName;
    }

    private static String firstNonBlank(String preferred, String fallback) {
        return String.isBlank(preferred) ? fallback : preferred;
    }

    private class Enrichment {
        OrdersClient.OrderView orderView;
        OrdersClient.AccountView accountView;

        Enrichment(OrdersClient.OrderView orderView, OrdersClient.AccountView accountView) {
            this.orderView = orderView;
            this.accountView = accountView;
        }
    }

    private class AccountPlan {
        String externalId;
        String friendlyId;
        String ordersName;
        String ordersStatus;
    }

    private class ApplyResult {
        Order__c order;
        String accountExternalId;
        AccountPlan account;
        List<Order_Event__c> rows;
    }
}
