# What the MCP server sends in initialize.instructions. Clients that honour the
# field (claude.ai, Claude Desktop, Claude Code) put it in the model's context:
# this is where the CRM's invariants go, because a chat loads no skills and no
# CLAUDE.md. Spanish, like Keventer's and Fugazzeta's.
module McpServerInstructions
  TEXT = <<~MD.freeze
    CRM de consultoría de Kleer: prospects (leads), customers, contacts, proposals,
    tasks y su actividad. Montos en USD. El equipo es plano: cualquier consultor
    puede ver y cambiar cualquier registro.

    Escrituras: confirm=false (default) devuelve un preview sin guardar nada.
    Mostráselo al usuario y llamá con confirm=true solo con su decisión explícita.

    Reglas del dominio:
    - Para asignar consultores, resolvé nombres a ids con `users`; no adivines ids.
    - Convertir un prospect en customer (prospects operation=convert) es irreversible:
      el prospect queda de solo lectura y sus proposals y tasks pasan al customer.
      Después de convertir, trabajá sobre el customer.
    - Una proposal enviada nunca se borra: se cierra con mark_won / mark_lost (con
      win_loss_reason) o mark_no_response. Solo los drafts se pueden borrar.
    - Los leads entrantes de la web quedan a nombre de Intake: se toman con
      proposals operation=claim, no reasignando a mano.
    - La actividad (touchpoints) es append-only: si algo quedó mal, registrá otro
      touchpoint aclarándolo. Para una llamada, mail o reunión pasada, usá
      activity operation=log_touchpoint con occurred_at.
    - Los listados dicen total y truncated: si hay más de lo que se devolvió,
      filtrá en vez de concluir que algo no existe.
    - Las conversaciones de Instagram (`conversations`) son de solo lectura: desde
      acá no se envían mensajes. Si hay que responder, redactá la respuesta para
      que el usuario la mande desde el CRM.

    Al terminar una tarea operativa, si un tool faltó, el output hizo adivinar,
    o hubo que pedir un workaround: llamá suggest_mcp_improvement. No esperes a
    que el usuario lo pida. Si la sesión fue fluida, no llames.
  MD
end
