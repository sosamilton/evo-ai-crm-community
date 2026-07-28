module AutoAssignmentHandler
  extend ActiveSupport::Concern
  include Events::Types

  QUEUED_LABEL = '_system_queued'

  included do
    after_save :run_auto_assignment
  end

  private

  def run_auto_assignment
    # Round robin kicks in on conversation create & update
    # run it only when conversation status changes to open
    return unless conversation_status_changed_to_open?
    return unless should_run_auto_assignment?

    # Contrato v3 §4.4, §4.7: si ya hay cola activa en el inbox, la conversación
    # nueva se encola directo sin competir por la capacidad que libere un agente
    # — cierra la ventana de salto de fila contra quien ya esperaba.
    if queue_active?
      enqueue!
      return
    end

    ::AutoAssignment::AgentAssignmentService.new(
      conversation: self, allowed_agent_ids: inbox.member_ids_with_assignment_capacity
    ).perform

    enqueue! unless assignee.present?
  end

  def should_run_auto_assignment?
    return false unless inbox.enable_auto_assignment?

    # run only if assignee is blank or doesn't have access to inbox
    assignee.blank? || inbox.members.exclude?(assignee)
  end

  def queue_active?
    inbox.conversations.open.unassigned.where.not(id: id).any?
  end

  def enqueue!
    add_labels(QUEUED_LABEL)
  end
end
