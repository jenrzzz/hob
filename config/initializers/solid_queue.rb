# As bin/jobs starts, before its workers do: say which backends' secrets this
# environment lacks (MissingSecrets). Run here rather than enqueued, because
# during a deploy the old container could take the job and check its own
# environment instead.
SolidQueue.on_start { MissingSecrets.report!("hob-jobs") }
