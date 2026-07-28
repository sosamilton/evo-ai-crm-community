class QueueReassignmentListener < BaseListener
  # Contrato v3 §4.2, §4.7: reasignación reactiva ante liberación de capacidad
  # (conversación resuelta) — sin polling. Delega el trabajo real a
  # QueueReassignmentJob (MutexApplicationJob) para resolver la conurrencia
  # con lock Redis.
  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    return if conversation.blank?

    ::QueueReassignmentJob.perform_later(inbox_id: conversation.inbox_id)
  end
end
