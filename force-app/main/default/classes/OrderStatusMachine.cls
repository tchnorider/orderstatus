public class OrderStatusMachine {
    public enum Disposition {
        Apply,
        Ignore,
        Wait
    }

    public class Decision {
        public Disposition disposition;
        public String status;

        public Decision(Disposition disposition, String status) {
            this.disposition = disposition;
            this.status = status;
        }
    }

    public static Decision decide(String currentStatus, String incomingStatus) {
        if (currentStatus == null) {
            if (incomingStatus == 'returned') {
                return new Decision(Disposition.Wait, null);
            }
            return new Decision(Disposition.Apply, incomingStatus);
        }
        if (currentStatus == 'returned') {
            return new Decision(Disposition.Ignore, currentStatus);
        }
        if (incomingStatus == 'returned') {
            if (currentStatus == 'sent' || currentStatus == 'cleared') {
                return new Decision(Disposition.Apply, 'returned');
            }
            return new Decision(Disposition.Wait, currentStatus);
        }
        Integer currentRank = rank(currentStatus);
        Integer incomingRank = rank(incomingStatus);
        if (incomingRank != null && currentRank != null && incomingRank > currentRank) {
            return new Decision(Disposition.Apply, incomingStatus);
        }
        return new Decision(Disposition.Ignore, currentStatus);
    }

    private static Integer rank(String status) {
        if (status == 'created') {
            return 0;
        }
        if (status == 'inProgress') {
            return 1;
        }
        if (status == 'waitingForParticipant') {
            return 2;
        }
        if (status == 'sent') {
            return 3;
        }
        if (status == 'cleared') {
            return 4;
        }
        return null;
    }
}
