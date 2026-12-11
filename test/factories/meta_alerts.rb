FactoryBot.define do
  factory :meta_alert do
    platform { "whatsapp" }
    field { "message_template_quality_update" }
    severity { "warning" }
    summary { "Plantilla «bienvenida»: la calidad bajó de GREEN a YELLOW" }
    payload { { "previous_quality_score" => "GREEN", "new_quality_score" => "YELLOW", "message_template_name" => "bienvenida" } }
    received_at { Time.current }

    trait :acknowledged do
      acknowledged_at { Time.current }
      association :acknowledged_by, factory: [ :user, :admin ]
    end
  end
end
