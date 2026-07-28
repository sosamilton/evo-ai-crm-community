class QueueReassignmentJob < MutexApplicationJob
  queue_as :default
  retry_on LockAcquisitionError, wait: 1.second, attempts: 8

  # Contrato v3 §4.2, §4.3, §4.7: intenta asignar la próxima conversación en
  # cola (waiting_since ASC) de un inbox — disparado por "conversación
  # resuelta" (QueueReassignmentListener) o "agente pasa a online"
  # (RoomChannel#update_subscription). Envuelto en lock Redis para evitar que
  # dos eventos casi simultáneos asignen la misma conversación a dos agentes.
  def perform(inbox_id:)
    with_lock(format(::Redis::Alfred::QUEUE_REASSIGNMENT_MUTEX, inbox_id: inbox_id)) do
      reassign_next(inbox_id)
    end
  end

  private

  def reassign_next(inbox_id)
    inbox = Inbox.find_by(id: inbox_id)
    return if inbox.blank?

    loop do
      next_conversation = inbox.conversations
                               .open.unassigned
                               .order(waiting_since: :asc)
                               .first
      break if next_conversation.blank?

      ::AutoAssignment::AgentAssignmentService.new(
        conversation: next_conversation,
        allowed_agent_ids: inbox.member_ids_with_assignment_capacity
      ).perform

      break if next_conversation.reload.assignee_id.blank?
    end
  end
end
