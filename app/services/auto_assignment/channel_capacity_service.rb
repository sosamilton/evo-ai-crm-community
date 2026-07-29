class AutoAssignment::ChannelCapacityService
  pattr_initialize [:inbox!]

  # Contrato v3 §3.5, §4.7: decide qué agentes son elegibles para recibir una
  # conversación de este canal — alcance de selección (assignment_scope) +
  # límite de capacidad (canal y/o equipo, con precedencia configurable en el
  # canal). No decide ONLINE status (eso lo sigue filtrando AgentAssignmentService)
  # ni qué agente específico recibe la conversación (AgentAssignmentService).
  def eligible_agent_ids
    candidates = inbox.assignment_scope_agent_ids
    return candidates if effective_limit.blank?

    counts = open_conversations_counts_for(candidates)
    candidates.select { |id| counts[id].to_i < effective_limit }
  end

  private

  def effective_limit
    return @effective_limit if defined?(@effective_limit)

    @effective_limit = case auto_assignment_config['capacity_precedence']
                        when 'team' then active_team_limit || channel_limit
                        else channel_limit || active_team_limit
                        end
  end

  def channel_limit
    auto_assignment_config['max_assignment_limit'].presence
  end

  def active_team_limit
    return nil unless auto_assignment_config['assignment_scope'] == 'teams'

    teams = Team.where(id: auto_assignment_config['team_ids'], limit_enabled: true)
                .where.not(max_assignment_limit: nil)
    teams.minimum(:max_assignment_limit)
  end

  def auto_assignment_config
    inbox.auto_assignment_config || {}
  end

  # Conteo cross-inbox (contrato v3 §3.2, §3.3): un agente puede integrar más
  # de un inbox del mismo grupo (ej. WhatsApp + Webchat), por lo que el
  # conteo de conversaciones abiertas no debe filtrarse por el inbox actual.
  # Un solo query agrupado en vez de N queries individuales.
  def open_conversations_counts_for(agent_ids)
    Conversation.open.where(assignee_id: agent_ids).group(:assignee_id).count
  end
end
