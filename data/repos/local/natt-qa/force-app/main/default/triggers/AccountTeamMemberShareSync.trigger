trigger AccountTeamMemberShareSync on AccountTeamMember (after insert, after delete) {
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            AccountTeamMemberShareSyncService.handleAfterInsert(Trigger.new);
        }
        if (Trigger.isDelete) {
            AccountTeamMemberShareSyncService.handleAfterDelete(Trigger.old);
        }
    }
}