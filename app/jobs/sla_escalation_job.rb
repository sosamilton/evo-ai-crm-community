class SlaEscalationJob < ApplicationJob
  queue_as :scheduled_jobs

  # Contrato v3 §7: escalación SLA a priority=urgent — cron simple, sin
  # Temporal. Sube a `urgent` las conversaciones en cola (open + unassigned)
  # que superaron el umbral de espera configurado, para que ganen prioridad
  # de asignación apenas se libere capacidad (QueueReassignmentJob ordena por
  # `waiting_since ASC`, pero el dashboard/priority ayuda a la visibilidad
  # de supervisor y a cualquier ordenamiento futuro por prioridad).
  DEFAULT_SLA_MINUTES = ENV.fetch('QUEUE_SLA_ESCALATION_MINUTES', 15).to_i

  def perform
    Inbox.where(enable_auto_assignment: true).find_each do |inbox|
      escalate_overdue_conversations(inbox)
    end
  end

  private

  def escalate_overdue_conversations(inbox)
    threshold_minutes = sla_minutes_for(inbox)
    return if threshold_minutes.to_i <= 0

    inbox.conversations.open.unassigned
         .where.not(priority: :urgent)
         .where('waiting_since IS NOT NULL AND waiting_since < ?', threshold_minutes.minutes.ago)
         .find_each { |conversation| conversation.update!(priority: :urgent) }
  end

  def sla_minutes_for(inbox)
    inbox.auto_assignment_config['sla_minutes'].presence || DEFAULT_SLA_MINUTES
  end
end
