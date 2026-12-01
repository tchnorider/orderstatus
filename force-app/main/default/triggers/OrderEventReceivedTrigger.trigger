trigger OrderEventReceivedTrigger on Order_Event_Received__e (after insert) {
    OrderEventWake.enqueueFrom(Trigger.new);
}
