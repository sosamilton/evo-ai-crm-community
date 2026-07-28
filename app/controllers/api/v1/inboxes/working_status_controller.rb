# frozen_string_literal: true

# Contrato v3 §7: endpoint recomendado, no bloqueante, desacoplado de la cola
# de reconexión (Fase 2). Consumido por integraciones externas (ej. Typebot)
# para decidir si esperar un handoff a agente humano o replanificar antes del
# cierre de horario laboral.
module Api
  module V1
    module Inboxes
      class WorkingStatusController < Api::V1::BaseController
        before_action :fetch_inbox

        require_permissions({ show: 'inboxes.read' })

        def show
          buffer_minutes = params[:buffer_minutes].presence || 0

          success_response(
            data: {
              working_now: @inbox.working_now?,
              closes_within_buffer: working_hour&.closes_within_buffer?(buffer_minutes) || false,
              queue_size: @inbox.conversations.open.unassigned.count
            },
            message: 'Inbox working status retrieved successfully'
          )
        end

        private

        def fetch_inbox
          @inbox = Inbox.find(params[:inbox_id])
          authorize @inbox, :show?
        end

        def working_hour
          @inbox.working_hours.today
        end
      end
    end
  end
end
