
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "agent_log": {
                  Row: {
                    "answer": string | null,"client_id": string,"cost_cents": number,"created_at": string,"id": string,"input_tokens": number,"kind": string,"model": string | null,"month": string,"output_tokens": number,"question": string,"reason": string | null,"row_count": number | null,"sql": string | null,"status": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "answer"?: string | null,"client_id": string,"cost_cents"?: number,"created_at"?: string,"id"?: string,"input_tokens"?: number,"kind"?: string,"model"?: string | null,"month": string,"output_tokens"?: number,"question": string,"reason"?: string | null,"row_count"?: number | null,"sql"?: string | null,"status": string,"user_id": string
                  }
                  Update: {
                    "answer"?: string | null,"client_id"?: string,"cost_cents"?: number,"created_at"?: string,"id"?: string,"input_tokens"?: number,"kind"?: string,"model"?: string | null,"month"?: string,"output_tokens"?: number,"question"?: string,"reason"?: string | null,"row_count"?: number | null,"sql"?: string | null,"status"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "agent_log_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "agent_log_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_catalog": {
                  Row: {
                    "columns": NonNullable<Json>,"description": string,"view_name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "columns": NonNullable<Json>,"description": string,"view_name": string
                  }
                  Update: {
                    "columns"?: NonNullable<Json>,"description"?: string,"view_name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"ai_model_prices": {
                  Row: {
                    "input_cents_per_million": number,"model": string,"output_cents_per_million": number
                  }
                  ComputedFields: never
                  Insert: {
                    "input_cents_per_million": number,"model": string,"output_cents_per_million": number
                  }
                  Update: {
                    "input_cents_per_million"?: number,"model"?: string,"output_cents_per_million"?: number
                  }
                  Relationships: [
                    
                  ]
                },"ai_settings": {
                  Row: {
                    "client_id": string,"monthly_allowance_cents": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"monthly_allowance_cents"?: number,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"monthly_allowance_cents"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_suggestions": {
                  Row: {
                    "agent_log_id": string,"client_id": string,"created_at": string,"decided_at": string | null,"decided_by": string | null,"expected_minutes": number,"id": string,"job_id": string,"kind": string,"reason": string,"start_time": string,"status": string,"user_id": string,"work_on": string
                  }
                  ComputedFields: never
                  Insert: {
                    "agent_log_id": string,"client_id": string,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"expected_minutes": number,"id"?: string,"job_id": string,"kind"?: string,"reason": string,"start_time": string,"status"?: string,"user_id": string,"work_on": string
                  }
                  Update: {
                    "agent_log_id"?: string,"client_id"?: string,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"expected_minutes"?: number,"id"?: string,"job_id"?: string,"kind"?: string,"reason"?: string,"start_time"?: string,"status"?: string,"user_id"?: string,"work_on"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_suggestions_agent_log_id_fkey"
      columns: ["agent_log_id"]
isOneToOne: false
      referencedRelation: "agent_log"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_agent_log_id_fkey"
      columns: ["agent_log_id"]
isOneToOne: false
      referencedRelation: "ai_question_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"assignments": {
                  Row: {
                    "assigned_by": string | null,"client_id": string,"created_at": string,"expected_minutes": number | null,"id": string,"job_id": string,"start_time": string | null,"updated_at": string,"user_id": string,"work_on": string
                  }
                  ComputedFields: never
                  Insert: {
                    "assigned_by"?: string | null,"client_id": string,"created_at"?: string,"expected_minutes"?: number | null,"id"?: string,"job_id": string,"start_time"?: string | null,"updated_at"?: string,"user_id": string,"work_on": string
                  }
                  Update: {
                    "assigned_by"?: string | null,"client_id"?: string,"created_at"?: string,"expected_minutes"?: number | null,"id"?: string,"job_id"?: string,"start_time"?: string | null,"updated_at"?: string,"user_id"?: string,"work_on"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignments_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"audit_log": {
                  Row: {
                    "action": string,"actor_user_id": string | null,"at": string,"changes": NonNullable<Json>,"client_id": string,"id": number,"row_id": string | null,"table_name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_user_id"?: string | null,"at"?: string,"changes": NonNullable<Json>,"client_id": string,"id"?: never,"row_id"?: string | null,"table_name": string
                  }
                  Update: {
                    "action"?: string,"actor_user_id"?: string | null,"at"?: string,"changes"?: NonNullable<Json>,"client_id"?: string,"id"?: never,"row_id"?: string | null,"table_name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"badges": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"code": string,"created_at": string,"created_by": string | null,"id": string,"person_id": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"code": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"person_id": string,"updated_by"?: string | null
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"code"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"person_id"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "badges_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "badges_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "badges_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "badges_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "badges_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"certification_kinds": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"id": string,"name": string,"notes": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"name": string,"notes"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"name"?: string,"notes"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "certification_kinds_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "certification_kinds_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"client_modules": {
                  Row: {
                    "client_id": string,"is_on": boolean,"module": string,"turned_off_at": string | null,"turned_on_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"is_on"?: boolean,"module": string,"turned_off_at"?: string | null,"turned_on_at"?: string | null
                  }
                  Update: {
                    "client_id"?: string,"is_on"?: boolean,"module"?: string,"turned_off_at"?: string | null,"turned_on_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "client_modules_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "client_modules_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "client_modules_module_fkey"
      columns: ["module"]
isOneToOne: false
      referencedRelation: "modules"
      referencedColumns: ["code"]
    }
                  ]
                },"client_role_permissions": {
                  Row: {
                    "client_id": string,"is_on": boolean,"permission": string,"role": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"is_on": boolean,"permission": string,"role": string
                  }
                  Update: {
                    "client_id"?: string,"is_on"?: boolean,"permission"?: string,"role"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "client_role_permissions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "client_role_permissions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "client_role_permissions_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["code"]
    }
                  ]
                },"clients": {
                  Row: {
                    "city": string | null,"country": string,"created_at": string,"currency": string,"id": string,"legal_name": string | null,"name": string,"phone": string | null,"plan_code": string,"postal_code": string | null,"province": string | null,"setup_done_at": string | null,"status": string,"street": string | null,"tax_number": string | null,"tax_registered": boolean | null,"time_zone": string,"foundation_details_missing": (string)[] | null
                  }
                  ComputedFields: "foundation_details_missing"
                  Insert: {
                    "city"?: string | null,"country"?: string,"created_at"?: string,"currency"?: string,"id"?: string,"legal_name"?: string | null,"name": string,"phone"?: string | null,"plan_code": string,"postal_code"?: string | null,"province"?: string | null,"setup_done_at"?: string | null,"status"?: string,"street"?: string | null,"tax_number"?: string | null,"tax_registered"?: boolean | null,"time_zone"?: string
                  }
                  Update: {
                    "city"?: string | null,"country"?: string,"created_at"?: string,"currency"?: string,"id"?: string,"legal_name"?: string | null,"name"?: string,"phone"?: string | null,"plan_code"?: string,"postal_code"?: string | null,"province"?: string | null,"setup_done_at"?: string | null,"status"?: string,"street"?: string | null,"tax_number"?: string | null,"tax_registered"?: boolean | null,"time_zone"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "clients_plan_code_fkey"
      columns: ["plan_code"]
isOneToOne: false
      referencedRelation: "plans"
      referencedColumns: ["code"]
    }
                  ]
                },"customer_equipment": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"id": string,"make": string | null,"model": string | null,"name": string,"notes": string | null,"serial": string | null,"site_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"make"?: string | null,"model"?: string | null,"name": string,"notes"?: string | null,"serial"?: string | null,"site_id": string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"make"?: string | null,"model"?: string | null,"name"?: string,"notes"?: string | null,"serial"?: string | null,"site_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "customer_equipment_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_equipment_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_equipment_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_equipment_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"customer_sites": {
                  Row: {
                    "archived_at": string | null,"city": string | null,"client_id": string,"created_at": string,"customer_id": string,"id": string,"name": string,"notes": string | null,"postal_code": string | null,"province": string | null,"street": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"city"?: string | null,"client_id": string,"created_at"?: string,"customer_id": string,"id"?: string,"name": string,"notes"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"city"?: string | null,"client_id"?: string,"created_at"?: string,"customer_id"?: string,"id"?: string,"name"?: string,"notes"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "customer_sites_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"customers": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"contact_name": string | null,"created_at": string,"email": string | null,"id": string,"name": string,"notes": string | null,"phone": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"contact_name"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"name": string,"notes"?: string | null,"phone"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"contact_name"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"name"?: string,"notes"?: string | null,"phone"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "customers_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customers_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"foundation_plan_overages": {
                  Row: {
                    "at": string,"by_user_id": string | null,"client_id": string,"email_claimed_at": string | null,"emailed_at": string | null,"id": string,"people_count": number,"person_id": string | null,"plan_max_people": number
                  }
                  ComputedFields: never
                  Insert: {
                    "at"?: string,"by_user_id"?: string | null,"client_id": string,"email_claimed_at"?: string | null,"emailed_at"?: string | null,"id"?: string,"people_count": number,"person_id"?: string | null,"plan_max_people": number
                  }
                  Update: {
                    "at"?: string,"by_user_id"?: string | null,"client_id"?: string,"email_claimed_at"?: string | null,"emailed_at"?: string | null,"id"?: string,"people_count"?: number,"person_id"?: string | null,"plan_max_people"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "foundation_plan_overages_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "foundation_plan_overages_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_buy_lines": {
                  Row: {
                    "cancelled_at": string | null,"cancelled_by": string | null,"client_id": string,"description": string | null,"id": string,"item_id": string | null,"needed_by": string | null,"note": string | null,"ordered_at": string | null,"ordered_by": string | null,"qty": number,"receive_move_id": string | null,"received_at": string | null,"received_by": string | null,"received_location_id": string | null,"requested_at": string,"requested_by": string | null,"status": string,"unit": string,"vendor_id": string | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cancelled_at"?: string | null,"cancelled_by"?: string | null,"client_id": string,"description"?: string | null,"id"?: string,"item_id"?: string | null,"needed_by"?: string | null,"note"?: string | null,"ordered_at"?: string | null,"ordered_by"?: string | null,"qty": number,"receive_move_id"?: string | null,"received_at"?: string | null,"received_by"?: string | null,"received_location_id"?: string | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"unit"?: string,"vendor_id"?: string | null,"work_order_id": string
                  }
                  Update: {
                    "cancelled_at"?: string | null,"cancelled_by"?: string | null,"client_id"?: string,"description"?: string | null,"id"?: string,"item_id"?: string | null,"needed_by"?: string | null,"note"?: string | null,"ordered_at"?: string | null,"ordered_by"?: string | null,"qty"?: number,"receive_move_id"?: string | null,"received_at"?: string | null,"received_by"?: string | null,"received_location_id"?: string | null,"requested_at"?: string,"requested_by"?: string | null,"status"?: string,"unit"?: string,"vendor_id"?: string | null,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_job_parts_v1"
      referencedColumns: ["move_id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_move_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_moves"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_location_id_fkey"
      columns: ["received_location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_items": {
                  Row: {
                    "archived": boolean,"barcode": string | null,"category": string | null,"client_id": string,"cost_cents": number,"created_at": string,"currency": string,"id": string,"name": string,"part_number": string,"price_cents": number,"reorder_level": number,"unit": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived"?: boolean,"barcode"?: string | null,"category"?: string | null,"client_id": string,"cost_cents"?: number,"created_at"?: string,"currency"?: string,"id"?: string,"name": string,"part_number": string,"price_cents"?: number,"reorder_level"?: number,"unit"?: string,"updated_at"?: string
                  }
                  Update: {
                    "archived"?: boolean,"barcode"?: string | null,"category"?: string | null,"client_id"?: string,"cost_cents"?: number,"created_at"?: string,"currency"?: string,"id"?: string,"name"?: string,"part_number"?: string,"price_cents"?: number,"reorder_level"?: number,"unit"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_items_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_items_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_locations": {
                  Row: {
                    "archived": boolean,"client_id": string,"created_at": string,"id": string,"name": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived"?: boolean,"client_id": string,"created_at"?: string,"id"?: string,"name": string,"updated_at"?: string
                  }
                  Update: {
                    "archived"?: boolean,"client_id"?: string,"created_at"?: string,"id"?: string,"name"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_locations_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_locations_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_moves": {
                  Row: {
                    "at": string,"by_user_id": string | null,"checkin_id": string | null,"client_id": string,"entry_no": number,"id": string,"item_id": string,"job_id": string | null,"kind": string,"location_id": string | null,"needs_review": boolean,"price_cents": number | null,"production_order_id": string | null,"production_order_no": number | null,"qty": number,"reason": string | null,"transfer_id": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "at"?: string,"by_user_id"?: string | null,"checkin_id"?: string | null,"client_id": string,"entry_no"?: never,"id"?: string,"item_id": string,"job_id"?: string | null,"kind": string,"location_id"?: string | null,"needs_review"?: boolean,"price_cents"?: number | null,"production_order_id"?: string | null,"production_order_no"?: number | null,"qty": number,"reason"?: string | null,"transfer_id"?: string | null,"work_order_id"?: string | null
                  }
                  Update: {
                    "at"?: string,"by_user_id"?: string | null,"checkin_id"?: string | null,"client_id"?: string,"entry_no"?: never,"id"?: string,"item_id"?: string,"job_id"?: string | null,"kind"?: string,"location_id"?: string | null,"needs_review"?: boolean,"price_cents"?: number | null,"production_order_id"?: string | null,"production_order_no"?: number | null,"qty"?: number,"reason"?: string | null,"transfer_id"?: string | null,"work_order_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_location_id_fkey"
      columns: ["location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_settings": {
                  Row: {
                    "client_id": string,"created_at": string,"id": string,"techs_see_prices": boolean,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"id"?: string,"techs_see_prices"?: boolean,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"id"?: string,"techs_see_prices"?: boolean,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "inventory_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"job_cert_warnings": {
                  Row: {
                    "checkin_id": string | null,"checkout_id": string | null,"client_id": string,"created_at": string,"id": string,"job_id": string,"message": string,"on_day": string | null,"source": string,"user_id": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "checkin_id"?: string | null,"checkout_id"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"job_id": string,"message": string,"on_day"?: string | null,"source": string,"user_id"?: string | null,"work_order_id"?: string | null
                  }
                  Update: {
                    "checkin_id"?: string | null,"checkout_id"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"job_id"?: string,"message"?: string,"on_day"?: string | null,"source"?: string,"user_id"?: string | null,"work_order_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_cert_warnings_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "job_checkouts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_checkout_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_cert_warnings_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_my_checkout_state_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_cert_warnings_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_my_work_order_checkout_state_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_cert_warnings_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_checkout_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_cert_warnings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_cert_warnings_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_cert_warnings_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_cert_warnings_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_cert_warnings_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"job_checkins": {
                  Row: {
                    "checkout_id": string,"client_id": string,"done_on": string | null,"id": string,"outcome": string,"parts_used": NonNullable<Json>,"problems": (string)[],"received_at": string,"review_note": string | null,"reviewed_at": string | null,"reviewed_by": string | null,"warnings": (string)[]
                  }
                  ComputedFields: never
                  Insert: {
                    "checkout_id": string,"client_id": string,"done_on"?: string | null,"id": string,"outcome": string,"parts_used"?: NonNullable<Json>,"problems"?: (string)[],"received_at"?: string,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"warnings"?: (string)[]
                  }
                  Update: {
                    "checkout_id"?: string,"client_id"?: string,"done_on"?: string | null,"id"?: string,"outcome"?: string,"parts_used"?: NonNullable<Json>,"problems"?: (string)[],"received_at"?: string,"review_note"?: string | null,"reviewed_at"?: string | null,"reviewed_by"?: string | null,"warnings"?: (string)[]
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_checkins_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "job_checkouts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkins_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_checkout_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_checkins_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_my_checkout_state_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_checkins_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_my_work_order_checkout_state_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_checkins_checkout_id_fkey"
      columns: ["checkout_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_checkout_v1"
      referencedColumns: ["checkout_id"]
    },{
      foreignKeyName: "job_checkins_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkins_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkins_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkins_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkins_reviewed_by_fkey"
      columns: ["reviewed_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"job_checkouts": {
                  Row: {
                    "checked_in_at": string | null,"checked_out_at": string,"client_id": string,"device_id": string,"id": string,"job_id": string,"packet": NonNullable<Json>,"recall_reason": string | null,"recalled_at": string | null,"recalled_by": string | null,"state": string,"user_id": string,"work_on": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "checked_in_at"?: string | null,"checked_out_at"?: string,"client_id": string,"device_id": string,"id"?: string,"job_id": string,"packet": NonNullable<Json>,"recall_reason"?: string | null,"recalled_at"?: string | null,"recalled_by"?: string | null,"state"?: string,"user_id": string,"work_on": string,"work_order_id": string
                  }
                  Update: {
                    "checked_in_at"?: string | null,"checked_out_at"?: string,"client_id"?: string,"device_id"?: string,"id"?: string,"job_id"?: string,"packet"?: NonNullable<Json>,"recall_reason"?: string | null,"recalled_at"?: string | null,"recalled_by"?: string | null,"state"?: string,"user_id"?: string,"work_on"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_checkouts_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_recalled_by_fkey"
      columns: ["recalled_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_recalled_by_fkey"
      columns: ["recalled_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_recalled_by_fkey"
      columns: ["recalled_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"job_notes": {
                  Row: {
                    "body": string,"checkin_id": string,"client_id": string,"id": string,"job_id": string,"user_id": string,"written_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"checkin_id": string,"client_id": string,"id": string,"job_id": string,"user_id": string,"written_at"?: string
                  }
                  Update: {
                    "body"?: string,"checkin_id"?: string,"client_id"?: string,"id"?: string,"job_id"?: string,"user_id"?: string,"written_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_notes_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_notes_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_notes_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"job_numbers": {
                  Row: {
                    "client_id": string,"id": string,"next_number": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"id"?: string,"next_number": number,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"id"?: string,"next_number"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_numbers_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_numbers_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"job_permit_costs": {
                  Row: {
                    "client_id": string,"cost_cents": number,"permit_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"cost_cents": number,"permit_id": string,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"cost_cents"?: number,"permit_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_permit_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_costs_permit_id_fkey"
      columns: ["permit_id"]
isOneToOne: true
      referencedRelation: "job_permits"
      referencedColumns: ["id"]
    }
                  ]
                },"job_permit_work_orders": {
                  Row: {
                    "client_id": string,"created_at": string,"id": string,"permit_id": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"id"?: string,"permit_id": string,"work_order_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"id"?: string,"permit_id"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_permit_work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_work_orders_permit_id_fkey"
      columns: ["permit_id"]
isOneToOne: false
      referencedRelation: "job_permits"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_permit_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_permit_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permit_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"job_permits": {
                  Row: {
                    "client_id": string,"cost_cents": number | null,"created_at": string,"created_by": string | null,"id": string,"issued_by": string | null,"job_id": string,"kind": string,"notes": string | null,"number": string | null,"status": string,"updated_at": string,"valid_from": string | null,"valid_to": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"cost_cents"?: number | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"issued_by"?: string | null,"job_id": string,"kind": string,"notes"?: string | null,"number"?: string | null,"status"?: string,"updated_at"?: string,"valid_from"?: string | null,"valid_to"?: string | null
                  }
                  Update: {
                    "client_id"?: string,"cost_cents"?: number | null,"created_at"?: string,"created_by"?: string | null,"id"?: string,"issued_by"?: string | null,"job_id"?: string,"kind"?: string,"notes"?: string | null,"number"?: string | null,"status"?: string,"updated_at"?: string,"valid_from"?: string | null,"valid_to"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_permits_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permits_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permits_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_permits_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permits_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permits_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_permits_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"job_photos": {
                  Row: {
                    "caption": string | null,"checkin_id": string,"client_id": string,"id": string,"job_id": string,"storage_path": string,"taken_at": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "caption"?: string | null,"checkin_id": string,"client_id": string,"id": string,"job_id": string,"storage_path": string,"taken_at"?: string | null,"user_id": string
                  }
                  Update: {
                    "caption"?: string | null,"checkin_id"?: string,"client_id"?: string,"id"?: string,"job_id"?: string,"storage_path"?: string,"taken_at"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_photos_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_photos_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_photos_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"job_time_entries": {
                  Row: {
                    "checkin_id": string,"client_id": string,"entered_by": string,"id": string,"job_id": string,"minutes": number,"user_id": string,"work_on": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "checkin_id": string,"client_id": string,"entered_by": string,"id": string,"job_id": string,"minutes": number,"user_id": string,"work_on": string,"work_order_id": string
                  }
                  Update: {
                    "checkin_id"?: string,"client_id"?: string,"entered_by"?: string,"id"?: string,"job_id"?: string,"minutes"?: number,"user_id"?: string,"work_on"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_time_entries_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_entered_by_fkey"
      columns: ["entered_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_time_entries_entered_by_fkey"
      columns: ["entered_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_entered_by_fkey"
      columns: ["entered_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_time_entries_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_time_entries_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_time_entries_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_time_entries_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"job_type_certifications": {
                  Row: {
                    "client_id": string,"created_at": string,"id": string,"job_type_id": string,"kind_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"id"?: string,"job_type_id": string,"kind_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"id"?: string,"job_type_id"?: string,"kind_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_type_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_type_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_type_certifications_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_type_certifications_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_type_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "certification_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_type_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "people_certification_kind_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"job_types": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"id": string,"name": string,"updated_at": string,"usual_labour_minutes": number | null
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"name": string,"updated_at"?: string,"usual_labour_minutes"?: number | null
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"name"?: string,"updated_at"?: string,"usual_labour_minutes"?: number | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "job_types_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_types_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs": {
                  Row: {
                    "cancel_reason": string | null,"client_id": string,"created_at": string,"created_by": string | null,"customer_id": string,"description": string,"done_by": string | null,"done_note": string | null,"done_on": string | null,"done_warnings": (string)[],"due_on": string | null,"equipment_id": string | null,"id": string,"job_type_id": string,"labour_minutes": number | null,"number": number,"quote_id": string | null,"site_id": string,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cancel_reason"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"customer_id": string,"description": string,"done_by"?: string | null,"done_note"?: string | null,"done_on"?: string | null,"done_warnings"?: (string)[],"due_on"?: string | null,"equipment_id"?: string | null,"id"?: string,"job_type_id": string,"labour_minutes"?: number | null,"number": number,"quote_id"?: string | null,"site_id": string,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "cancel_reason"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"customer_id"?: string,"description"?: string,"done_by"?: string | null,"done_note"?: string | null,"done_on"?: string | null,"done_warnings"?: (string)[],"due_on"?: string | null,"equipment_id"?: string | null,"id"?: string,"job_type_id"?: string,"labour_minutes"?: number | null,"number"?: number,"quote_id"?: string | null,"site_id"?: string,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "jobs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "jobs_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "jobs_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customer_equipment"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customers_equipment_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_settings": {
                  Row: {
                    "client_id": string,"id": string,"time_per_person_on": boolean,"updated_at": string,"work_orders_on": boolean
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"id"?: string,"time_per_person_on"?: boolean,"updated_at"?: string,"work_orders_on"?: boolean
                  }
                  Update: {
                    "client_id"?: string,"id"?: string,"time_per_person_on"?: boolean,"updated_at"?: string,"work_orders_on"?: boolean
                  }
                  Relationships: [
                    {
      foreignKeyName: "jobs_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"manual_pages": {
                  Row: {
                    "body": string,"client_id": string,"id": string,"manual_id": string,"page": number,"search": unknown
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"client_id": string,"id"?: string,"manual_id": string,"page": number,"search"?: never
                  }
                  Update: {
                    "body"?: string,"client_id"?: string,"id"?: string,"manual_id"?: string,"page"?: number,"search"?: never
                  }
                  Relationships: [
                    {
      foreignKeyName: "manual_pages_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manual_pages_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manual_pages_manual"
      columns: ["manual_id","client_id"]
isOneToOne: false
      referencedRelation: "manuals"
      referencedColumns: ["id","client_id"]
    },{
      foreignKeyName: "manual_pages_manual"
      columns: ["manual_id","client_id"]
isOneToOne: false
      referencedRelation: "manuals_v1"
      referencedColumns: ["id","client_id"]
    }
                  ]
                },"manuals": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"created_by": string | null,"failed_reason": string | null,"file_bytes": number,"file_path": string,"id": string,"make": string | null,"model": string | null,"pages": number | null,"status": string,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"failed_reason"?: string | null,"file_bytes": number,"file_path"?: string,"id"?: string,"make"?: string | null,"model"?: string | null,"pages"?: number | null,"status"?: string,"title": string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"failed_reason"?: string | null,"file_bytes"?: number,"file_path"?: string,"id"?: string,"make"?: string | null,"model"?: string | null,"pages"?: number | null,"status"?: string,"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "manuals_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_bom_lines": {
                  Row: {
                    "client_id": string,"created_at": string,"id": string,"part_id": string,"position": number,"product_id": string,"qty": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"id"?: string,"part_id": string,"position"?: number,"product_id": string,"qty": number,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"id"?: string,"part_id"?: string,"position"?: number,"product_id"?: string,"qty"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mfg_bom_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_bom_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_bom_lines_part_id_fkey"
      columns: ["part_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_bom_lines_part_id_fkey"
      columns: ["part_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_bom_lines_product_id_fkey"
      columns: ["product_id"]
isOneToOne: false
      referencedRelation: "mfg_products"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_order_steps": {
                  Row: {
                    "client_id": string,"created_at": string,"done_at": string | null,"id": string,"order_id": string,"person_id": string | null,"step_id": string,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"done_at"?: string | null,"id"?: string,"order_id": string,"person_id"?: string | null,"step_id": string,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"done_at"?: string | null,"id"?: string,"order_id"?: string,"person_id"?: string | null,"step_id"?: string,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "mfg_order_steps_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "mfg_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "mfg_orders_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_step_id_fkey"
      columns: ["step_id"]
isOneToOne: false
      referencedRelation: "mfg_routing_steps"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_orders": {
                  Row: {
                    "client_id": string,"created_at": string,"created_by": string | null,"done_at": string | null,"done_by": string | null,"due_on": string | null,"id": string,"job_id": string | null,"number": number,"product_id": string,"qty": number,"started_at": string | null,"status": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"created_by"?: string | null,"done_at"?: string | null,"done_by"?: string | null,"due_on"?: string | null,"id"?: string,"job_id"?: string | null,"number": number,"product_id": string,"qty": number,"started_at"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"created_by"?: string | null,"done_at"?: string | null,"done_by"?: string | null,"due_on"?: string | null,"id"?: string,"job_id"?: string | null,"number"?: number,"product_id"?: string,"qty"?: number,"started_at"?: string | null,"status"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mfg_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "mfg_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "mfg_orders_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_done_by_fkey"
      columns: ["done_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_product_id_fkey"
      columns: ["product_id"]
isOneToOne: false
      referencedRelation: "mfg_products"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_products": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"created_by": string | null,"id": string,"notes": string | null,"part_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"notes"?: string | null,"part_id": string,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"notes"?: string | null,"part_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mfg_products_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_products_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_products_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "mfg_products_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_products_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_products_part_id_fkey"
      columns: ["part_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_products_part_id_fkey"
      columns: ["part_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_routing_steps": {
                  Row: {
                    "cert_type_id": string | null,"client_id": string,"created_at": string,"id": string,"name": string,"position": number,"product_id": string,"run_minutes_each": number,"setup_minutes": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cert_type_id"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"name": string,"position"?: number,"product_id": string,"run_minutes_each"?: number,"setup_minutes"?: number,"updated_at"?: string
                  }
                  Update: {
                    "cert_type_id"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"name"?: string,"position"?: number,"product_id"?: string,"run_minutes_each"?: number,"setup_minutes"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mfg_routing_steps_cert_type_id_fkey"
      columns: ["cert_type_id"]
isOneToOne: false
      referencedRelation: "certification_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_routing_steps_cert_type_id_fkey"
      columns: ["cert_type_id"]
isOneToOne: false
      referencedRelation: "people_certification_kind_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_routing_steps_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_routing_steps_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_routing_steps_product_id_fkey"
      columns: ["product_id"]
isOneToOne: false
      referencedRelation: "mfg_products"
      referencedColumns: ["id"]
    }
                  ]
                },"module_versions": {
                  Row: {
                    "module": string,"updated_at": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "module": string,"updated_at"?: string,"version": string
                  }
                  Update: {
                    "module"?: string,"updated_at"?: string,"version"?: string
                  }
                  Relationships: [
                    
                  ]
                },"modules": {
                  Row: {
                    "built": boolean,"code": string,"core": boolean,"name": string,"requires": (string)[]
                  }
                  ComputedFields: never
                  Insert: {
                    "built"?: boolean,"code": string,"core"?: boolean,"name": string,"requires"?: (string)[]
                  }
                  Update: {
                    "built"?: boolean,"code"?: string,"core"?: boolean,"name"?: string,"requires"?: (string)[]
                  }
                  Relationships: [
                    
                  ]
                },"money_change_orders": {
                  Row: {
                    "answer_by_name": string | null,"answer_how": string | null,"answered_on": string | null,"approved_at": string | null,"approved_by": string | null,"client_id": string,"created_at": string,"created_by": string | null,"currency": string | null,"good_until": string | null,"id": string,"job_id": string,"number": number,"reason": string | null,"recorded_at": string | null,"recorded_by": string | null,"status": string,"title": string,"total_cents": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"currency"?: string | null,"good_until"?: string | null,"id"?: string,"job_id": string,"number": number,"reason"?: string | null,"recorded_at"?: string | null,"recorded_by"?: string | null,"status"?: string,"title"?: string,"total_cents"?: number,"updated_at"?: string
                  }
                  Update: {
                    "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"currency"?: string | null,"good_until"?: string | null,"id"?: string,"job_id"?: string,"number"?: number,"reason"?: string | null,"recorded_at"?: string | null,"recorded_by"?: string | null,"status"?: string,"title"?: string,"total_cents"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_change_orders_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_change_orders_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_change_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_change_orders_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"money_invoice_lines": {
                  Row: {
                    "amount_cents": number,"billed_invoice_id": string | null,"client_id": string,"created_at": string,"description": string,"id": string,"invoice_id": string,"kind": string,"part_number": string | null,"position": number,"qty": number,"unit_price_cents": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents"?: number,"billed_invoice_id"?: string | null,"client_id": string,"created_at"?: string,"description": string,"id"?: string,"invoice_id": string,"kind": string,"part_number"?: string | null,"position"?: number,"qty": number,"unit_price_cents": number,"updated_at"?: string
                  }
                  Update: {
                    "amount_cents"?: number,"billed_invoice_id"?: string | null,"client_id"?: string,"created_at"?: string,"description"?: string,"id"?: string,"invoice_id"?: string,"kind"?: string,"part_number"?: string | null,"position"?: number,"qty"?: number,"unit_price_cents"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_invoice_lines_billed_invoice_id_fkey"
      columns: ["billed_invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoice_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_billed_invoice_id_fkey"
      columns: ["billed_invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_billed_invoice_id_fkey"
      columns: ["billed_invoice_id"]
isOneToOne: false
      referencedRelation: "money_job_invoice_v1"
      referencedColumns: ["invoice_id"]
    },{
      foreignKeyName: "money_invoice_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoice_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoice_lines_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_job_invoice_v1"
      referencedColumns: ["invoice_id"]
    }
                  ]
                },"money_invoices": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"client_id": string,"created_at": string,"created_by": string | null,"currency": string,"customer_id": string,"due_on": string | null,"id": string,"issued_on": string | null,"job_id": string | null,"kind": string,"note": string | null,"number": number | null,"percent": number | null,"sequence": number | null,"status": string,"subtotal_cents": number,"tax_cents": number,"tax_name": string,"tax_rate_percent": number,"total_cents": number,"updated_at": string,"void_reason": string | null,"voided_at": string | null,"voided_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"currency": string,"customer_id": string,"due_on"?: string | null,"id"?: string,"issued_on"?: string | null,"job_id"?: string | null,"kind"?: string,"note"?: string | null,"number"?: number | null,"percent"?: number | null,"sequence"?: number | null,"status"?: string,"subtotal_cents"?: number,"tax_cents"?: number,"tax_name": string,"tax_rate_percent": number,"total_cents"?: number,"updated_at"?: string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Update: {
                    "approved_at"?: string | null,"approved_by"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"currency"?: string,"customer_id"?: string,"due_on"?: string | null,"id"?: string,"issued_on"?: string | null,"job_id"?: string | null,"kind"?: string,"note"?: string | null,"number"?: number | null,"percent"?: number | null,"sequence"?: number | null,"status"?: string,"subtotal_cents"?: number,"tax_cents"?: number,"tax_name"?: string,"tax_rate_percent"?: number,"total_cents"?: number,"updated_at"?: string,"void_reason"?: string | null,"voided_at"?: string | null,"voided_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_invoices_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_voided_by_fkey"
      columns: ["voided_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_invoices_voided_by_fkey"
      columns: ["voided_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_voided_by_fkey"
      columns: ["voided_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"money_outside_billing": {
                  Row: {
                    "client_id": string,"created_at": string,"how": string,"id": string,"markup_percent": number | null,"updated_at": string,"updated_by": string | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"how": string,"id"?: string,"markup_percent"?: number | null,"updated_at"?: string,"updated_by"?: string | null,"work_order_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"how"?: string,"id"?: string,"markup_percent"?: number | null,"updated_at"?: string,"updated_by"?: string | null,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_outside_billing_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_billing_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_billing_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_outside_billing_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_billing_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_billing_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_outside_billing_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_outside_billing_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_billing_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"money_outside_costs": {
                  Row: {
                    "actual_cost_cents": number,"client_id": string,"created_at": string,"id": string,"updated_at": string,"updated_by": string | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actual_cost_cents": number,"client_id": string,"created_at"?: string,"id"?: string,"updated_at"?: string,"updated_by"?: string | null,"work_order_id": string
                  }
                  Update: {
                    "actual_cost_cents"?: number,"client_id"?: string,"created_at"?: string,"id"?: string,"updated_at"?: string,"updated_by"?: string | null,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_outside_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_outside_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_outside_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_outside_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_outside_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"money_payments": {
                  Row: {
                    "amount_cents": number,"by_user_id": string | null,"client_id": string,"created_at": string,"id": string,"invoice_id": string,"method": string,"note": string | null,"paid_on": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents": number,"by_user_id"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"invoice_id": string,"method": string,"note"?: string | null,"paid_on": string
                  }
                  Update: {
                    "amount_cents"?: number,"by_user_id"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"invoice_id"?: string,"method"?: string,"note"?: string | null,"paid_on"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_payments_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_payments_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoice_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_invoices"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_payments_invoice_id_fkey"
      columns: ["invoice_id"]
isOneToOne: false
      referencedRelation: "money_job_invoice_v1"
      referencedColumns: ["invoice_id"]
    }
                  ]
                },"money_planned_work_orders": {
                  Row: {
                    "change_order_id": string | null,"client_id": string,"created_at": string,"id": string,"kind": string,"position": number,"quote_id": string | null,"title": string,"vendor_id": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "change_order_id"?: string | null,"client_id": string,"created_at"?: string,"id"?: string,"kind"?: string,"position"?: number,"quote_id"?: string | null,"title": string,"vendor_id"?: string | null,"work_order_id"?: string | null
                  }
                  Update: {
                    "change_order_id"?: string | null,"client_id"?: string,"created_at"?: string,"id"?: string,"kind"?: string,"position"?: number,"quote_id"?: string | null,"title"?: string,"vendor_id"?: string | null,"work_order_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_planned_work_orders_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_job_agreed_v1"
      referencedColumns: ["quote_id"]
    },{
      foreignKeyName: "money_planned_work_orders_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quote_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quotes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_planned_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "money_planned_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_planned_work_orders_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"money_quote_documents": {
                  Row: {
                    "change_order_id": string | null,"client_id": string,"file_name": string,"id": string,"quote_id": string | null,"storage_path": string,"uploaded_at": string,"uploaded_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "change_order_id"?: string | null,"client_id": string,"file_name": string,"id"?: string,"quote_id"?: string | null,"storage_path": string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Update: {
                    "change_order_id"?: string | null,"client_id"?: string,"file_name"?: string,"id"?: string,"quote_id"?: string | null,"storage_path"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_quote_documents_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_job_agreed_v1"
      referencedColumns: ["quote_id"]
    },{
      foreignKeyName: "money_quote_documents_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quote_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quotes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_quote_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"money_quote_lines": {
                  Row: {
                    "amount_cents": number,"change_order_id": string | null,"client_id": string,"created_at": string,"description": string,"id": string,"kind": string,"planned_work_order_id": string | null,"position": number,"qty": number,"quote_id": string | null,"unit_price_cents": number,"vendor_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_cents"?: number,"change_order_id"?: string | null,"client_id": string,"created_at"?: string,"description"?: string,"id"?: string,"kind"?: string,"planned_work_order_id"?: string | null,"position"?: number,"qty"?: number,"quote_id"?: string | null,"unit_price_cents"?: number,"vendor_id"?: string | null
                  }
                  Update: {
                    "amount_cents"?: number,"change_order_id"?: string | null,"client_id"?: string,"created_at"?: string,"description"?: string,"id"?: string,"kind"?: string,"planned_work_order_id"?: string | null,"position"?: number,"qty"?: number,"quote_id"?: string | null,"unit_price_cents"?: number,"vendor_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_quote_lines_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_change_order_id_fkey"
      columns: ["change_order_id"]
isOneToOne: false
      referencedRelation: "money_change_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_planned_work_order_id_fkey"
      columns: ["planned_work_order_id"]
isOneToOne: false
      referencedRelation: "money_planned_work_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_job_agreed_v1"
      referencedColumns: ["quote_id"]
    },{
      foreignKeyName: "money_quote_lines_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quote_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_quote_id_fkey"
      columns: ["quote_id"]
isOneToOne: false
      referencedRelation: "money_quotes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quote_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    }
                  ]
                },"money_quotes": {
                  Row: {
                    "answer_by_name": string | null,"answer_how": string | null,"answered_on": string | null,"approved_at": string | null,"approved_by": string | null,"client_id": string,"copied_from": string | null,"created_at": string,"created_by": string | null,"currency": string | null,"customer_id": string | null,"equipment_id": string | null,"estimate_cents": number | null,"good_until": string | null,"hourly_rate_cents": number | null,"id": string,"job_id": string | null,"job_type_id": string | null,"notes": string | null,"number": number,"recorded_at": string | null,"recorded_by": string | null,"site_id": string | null,"status": string,"style": string,"title": string,"total_cents": number,"updated_at": string,"money_quote_agreed": number | null
                  }
                  ComputedFields: "money_quote_agreed"
                  Insert: {
                    "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"client_id": string,"copied_from"?: string | null,"created_at"?: string,"created_by"?: string | null,"currency"?: string | null,"customer_id"?: string | null,"equipment_id"?: string | null,"estimate_cents"?: number | null,"good_until"?: string | null,"hourly_rate_cents"?: number | null,"id"?: string,"job_id"?: string | null,"job_type_id"?: string | null,"notes"?: string | null,"number": number,"recorded_at"?: string | null,"recorded_by"?: string | null,"site_id"?: string | null,"status"?: string,"style"?: string,"title"?: string,"total_cents"?: number,"updated_at"?: string
                  }
                  Update: {
                    "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"approved_at"?: string | null,"approved_by"?: string | null,"client_id"?: string,"copied_from"?: string | null,"created_at"?: string,"created_by"?: string | null,"currency"?: string | null,"customer_id"?: string | null,"equipment_id"?: string | null,"estimate_cents"?: number | null,"good_until"?: string | null,"hourly_rate_cents"?: number | null,"id"?: string,"job_id"?: string | null,"job_type_id"?: string | null,"notes"?: string | null,"number"?: number,"recorded_at"?: string | null,"recorded_by"?: string | null,"site_id"?: string | null,"status"?: string,"style"?: string,"title"?: string,"total_cents"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_job_agreed_v1"
      referencedColumns: ["quote_id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_quote_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_quotes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_quotes_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customer_equipment"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customers_equipment_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_quotes_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_recorded_by_fkey"
      columns: ["recorded_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_settings": {
                  Row: {
                    "client_id": string,"created_at": string,"currency": string,"default_markup_percent": number | null,"id": string,"labour_rate_cents_per_h": number | null,"next_invoice_number": number | null,"next_quote_number": number,"payment_terms_days": number | null,"quotes_required": boolean,"tax_name": string | null,"tax_rate_percent": number | null,"updated_at": string,"money_settings_can_number": boolean | null
                  }
                  ComputedFields: "money_settings_can_number"
                  Insert: {
                    "client_id": string,"created_at"?: string,"currency": string,"default_markup_percent"?: number | null,"id"?: string,"labour_rate_cents_per_h"?: number | null,"next_invoice_number"?: number | null,"next_quote_number"?: number,"payment_terms_days"?: number | null,"quotes_required"?: boolean,"tax_name"?: string | null,"tax_rate_percent"?: number | null,"updated_at"?: string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"currency"?: string,"default_markup_percent"?: number | null,"id"?: string,"labour_rate_cents_per_h"?: number | null,"next_invoice_number"?: number | null,"next_quote_number"?: number,"payment_terms_days"?: number | null,"quotes_required"?: boolean,"tax_name"?: string | null,"tax_rate_percent"?: number | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "money_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"people_settings": {
                  Row: {
                    "client_id": string,"id": string,"tracks_certifications": boolean,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"id"?: string,"tracks_certifications": boolean,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "client_id"?: string,"id"?: string,"tracks_certifications"?: boolean,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "people_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "people_settings_client_id_fkey"
      columns: ["client_id"]
isOneToOne: true
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"person_certifications": {
                  Row: {
                    "client_id": string,"created_at": string,"expires_on": string | null,"id": string,"issued_on": string,"kind_id": string,"note": string | null,"updated_at": string,"updated_by": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"expires_on"?: string | null,"id"?: string,"issued_on": string,"kind_id": string,"note"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"user_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"expires_on"?: string | null,"id"?: string,"issued_on"?: string,"kind_id"?: string,"note"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "person_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "certification_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "people_certification_kind_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"person_menu": {
                  Row: {
                    "client_id": string,"module_code": string,"shown": boolean,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"module_code": string,"shown": boolean,"user_id": string
                  }
                  Update: {
                    "client_id"?: string,"module_code"?: string,"shown"?: boolean,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "person_menu_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_menu_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_menu_module_code_fkey"
      columns: ["module_code"]
isOneToOne: false
      referencedRelation: "modules"
      referencedColumns: ["code"]
    },{
      foreignKeyName: "person_menu_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "person_menu_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_menu_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"person_permissions": {
                  Row: {
                    "client_id": string,"is_on": boolean,"permission": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"is_on": boolean,"permission": string,"user_id": string
                  }
                  Update: {
                    "client_id"?: string,"is_on"?: boolean,"permission"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "person_permissions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_permissions_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_permissions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "person_permissions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_permissions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"plans": {
                  Row: {
                    "code": string,"currency": string,"max_people": number,"name": string,"price_cents": number
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"currency"?: string,"max_people": number,"name": string,"price_cents": number
                  }
                  Update: {
                    "code"?: string,"currency"?: string,"max_people"?: number,"name"?: string,"price_cents"?: number
                  }
                  Relationships: [
                    
                  ]
                },"roles": {
                  Row: {
                    "code": string,"description": string,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"description": string,"name": string
                  }
                  Update: {
                    "code"?: string,"description"?: string,"name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"scans": {
                  Row: {
                    "action": string,"badge_code": string,"client_id": string,"id": string,"key_id": string,"person_id": string | null,"received_at": string,"result": string,"scanned_at": string,"station_id": string,"warnings": NonNullable<Json>,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"badge_code": string,"client_id": string,"id"?: string,"key_id": string,"person_id"?: string | null,"received_at"?: string,"result": string,"scanned_at": string,"station_id": string,"warnings"?: NonNullable<Json>,"work_order_id"?: string | null
                  }
                  Update: {
                    "action"?: string,"badge_code"?: string,"client_id"?: string,"id"?: string,"key_id"?: string,"person_id"?: string | null,"received_at"?: string,"result"?: string,"scanned_at"?: string,"station_id"?: string,"warnings"?: NonNullable<Json>,"work_order_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_key_id_fkey"
      columns: ["key_id"]
isOneToOne: false
      referencedRelation: "station_keys"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_station_id_fkey"
      columns: ["station_id"]
isOneToOne: false
      referencedRelation: "stations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"setup_steps": {
                  Row: {
                    "add_on": boolean,"after": (string)[],"module": string,"required": boolean,"screen": string,"title": string
                  }
                  ComputedFields: never
                  Insert: {
                    "add_on"?: boolean,"after"?: (string)[],"module": string,"required"?: boolean,"screen": string,"title": string
                  }
                  Update: {
                    "add_on"?: boolean,"after"?: (string)[],"module"?: string,"required"?: boolean,"screen"?: string,"title"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "setup_steps_module_fkey"
      columns: ["module"]
isOneToOne: true
      referencedRelation: "modules"
      referencedColumns: ["code"]
    }
                  ]
                },"station_keys": {
                  Row: {
                    "client_id": string,"created_at": string,"created_by": string | null,"id": string,"key_hash": string,"label": string | null,"last_refused_at": string | null,"last_used_at": string | null,"refused_count": number,"revoked_at": string | null,"revoked_by": string | null,"station_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"key_hash": string,"label"?: string | null,"last_refused_at"?: string | null,"last_used_at"?: string | null,"refused_count"?: number,"revoked_at"?: string | null,"revoked_by"?: string | null,"station_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"key_hash"?: string,"label"?: string | null,"last_refused_at"?: string | null,"last_used_at"?: string | null,"refused_count"?: number,"revoked_at"?: string | null,"revoked_by"?: string | null,"station_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "station_keys_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "station_keys_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_revoked_by_fkey"
      columns: ["revoked_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "station_keys_revoked_by_fkey"
      columns: ["revoked_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_revoked_by_fkey"
      columns: ["revoked_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "station_keys_station_id_fkey"
      columns: ["station_id"]
isOneToOne: false
      referencedRelation: "stations"
      referencedColumns: ["id"]
    }
                  ]
                },"stations": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"created_by": string | null,"id": string,"kind": string,"name": string,"place": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "archived_at"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind": string,"name": string,"place"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "archived_at"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"kind"?: string,"name"?: string,"place"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "stations_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "stations_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "stations_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "stations_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "stations_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"users": {
                  Row: {
                    "client_id": string,"created_at": string,"email": string,"full_name": string,"id": string,"role": string,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"email": string,"full_name": string,"id": string,"role": string,"status"?: string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"email"?: string,"full_name"?: string,"id"?: string,"role"?: string,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "users_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "users_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "users_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["code"]
    }
                  ]
                },"vendors": {
                  Row: {
                    "account_number": string | null,"archived_at": string | null,"city": string | null,"client_id": string,"contact_name": string | null,"created_at": string,"email": string | null,"id": string,"kind": string,"name": string,"notes": string | null,"payment_terms": string | null,"phone": string | null,"postal_code": string | null,"province": string | null,"street": string | null,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "account_number"?: string | null,"archived_at"?: string | null,"city"?: string | null,"client_id": string,"contact_name"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"kind"?: string,"name": string,"notes"?: string | null,"payment_terms"?: string | null,"phone"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"updated_at"?: string
                  }
                  Update: {
                    "account_number"?: string | null,"archived_at"?: string | null,"city"?: string | null,"client_id"?: string,"contact_name"?: string | null,"created_at"?: string,"email"?: string | null,"id"?: string,"kind"?: string,"name"?: string,"notes"?: string | null,"payment_terms"?: string | null,"phone"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "vendors_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendors_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_certifications": {
                  Row: {
                    "client_id": string,"created_at": string,"id": string,"kind_id": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"id"?: string,"kind_id": string,"work_order_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"id"?: string,"kind_id"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_order_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_certifications_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "certification_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "people_certification_kind_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_certifications_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_certifications_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_certifications_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_certifications_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_documents": {
                  Row: {
                    "client_id": string,"file_name": string,"id": string,"job_id": string,"kind": string,"permit_id": string | null,"storage_path": string,"uploaded_at": string,"uploaded_by": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"file_name": string,"id"?: string,"job_id": string,"kind"?: string,"permit_id"?: string | null,"storage_path": string,"uploaded_at"?: string,"uploaded_by"?: string | null,"work_order_id"?: string | null
                  }
                  Update: {
                    "client_id"?: string,"file_name"?: string,"id"?: string,"job_id"?: string,"kind"?: string,"permit_id"?: string | null,"storage_path"?: string,"uploaded_at"?: string,"uploaded_by"?: string | null,"work_order_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_order_documents_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_permit_id_fkey"
      columns: ["permit_id"]
isOneToOne: false
      referencedRelation: "job_permits"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_documents_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_documents_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_documents_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_people": {
                  Row: {
                    "assigned_at": string,"assigned_by": string | null,"client_id": string,"id": string,"role": string,"user_id": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "assigned_at"?: string,"assigned_by"?: string | null,"client_id": string,"id"?: string,"role": string,"user_id": string,"work_order_id": string
                  }
                  Update: {
                    "assigned_at"?: string,"assigned_by"?: string | null,"client_id"?: string,"id"?: string,"role"?: string,"user_id"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_order_people_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_vendor_costs": {
                  Row: {
                    "client_id": string,"cost_cents": number,"updated_at": string,"updated_by": string | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"cost_cents": number,"updated_at"?: string,"updated_by"?: string | null,"work_order_id": string
                  }
                  Update: {
                    "client_id"?: string,"cost_cents"?: number,"updated_at"?: string,"updated_by"?: string | null,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_order_vendor_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_vendor_costs_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_vendor_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_vendor_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_vendor_costs_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_vendor_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_vendor_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_vendor_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_vendor_costs_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: true
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_waits_for": {
                  Row: {
                    "client_id": string,"created_at": string,"created_by": string | null,"id": string,"waits_for_id": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"waits_for_id": string,"work_order_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: string,"waits_for_id"?: string,"work_order_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_order_waits_for_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_waits_for_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_waits_for_id_fkey"
      columns: ["waits_for_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_waits_for_waits_for_id_fkey"
      columns: ["waits_for_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_waits_for_waits_for_id_fkey"
      columns: ["waits_for_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_waits_for_id_fkey"
      columns: ["waits_for_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_waits_for_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_waits_for_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_waits_for_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_orders": {
                  Row: {
                    "change_order_id": string | null,"client_id": string,"created_at": string,"created_by": string | null,"done_warnings": (string)[],"expected_minutes": number | null,"id": string,"job_id": string,"kind": string,"notes": string | null,"number": number,"start_time": string | null,"status": string,"title": string,"updated_at": string,"vendor_id": string | null,"vendor_quote_good_until": string | null,"work_on": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "change_order_id"?: string | null,"client_id": string,"created_at"?: string,"created_by"?: string | null,"done_warnings"?: (string)[],"expected_minutes"?: number | null,"id"?: string,"job_id": string,"kind"?: string,"notes"?: string | null,"number": number,"start_time"?: string | null,"status"?: string,"title": string,"updated_at"?: string,"vendor_id"?: string | null,"vendor_quote_good_until"?: string | null,"work_on"?: string | null
                  }
                  Update: {
                    "change_order_id"?: string | null,"client_id"?: string,"created_at"?: string,"created_by"?: string | null,"done_warnings"?: (string)[],"expected_minutes"?: number | null,"id"?: string,"job_id"?: string,"kind"?: string,"notes"?: string | null,"number"?: number,"start_time"?: string | null,"status"?: string,"title"?: string,"updated_at"?: string,"vendor_id"?: string | null,"vendor_quote_good_until"?: string | null,"work_on"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "ai_question_v1": {
                  Row: {
                    "answer": string | null,"cost_cents": number,"created_at": string,"id": string,"month": string,"person_name": string | null,"question": string,"reason": string | null,"row_count": number | null,"sql": string | null,"status": string,"user_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "agent_log_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"ai_suggestion_v1": {
                  Row: {
                    "agent_log_id": string,"created_at": string,"decided_at": string | null,"decided_by": string | null,"decided_by_name": string | null,"expected_minutes": number,"id": string,"job_id": string,"job_number": number | null,"job_type_name": string | null,"person_name": string | null,"reason": string,"start_time": string,"status": string,"user_id": string,"work_on": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "ai_suggestions_agent_log_id_fkey"
      columns: ["agent_log_id"]
isOneToOne: false
      referencedRelation: "agent_log"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_agent_log_id_fkey"
      columns: ["agent_log_id"]
isOneToOne: false
      referencedRelation: "ai_question_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_decided_by_fkey"
      columns: ["decided_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_suggestions_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"customers_customer_v1": {
                  Row: {
                    "archived": boolean | null,"contact_name": string | null,"email": string | null,"id": string,"name": string,"phone": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "archived"?: never,"contact_name"?: string | null,"email"?: string | null,"id"?: string | null,"name"?: string | null,"phone"?: string | null
                         }
                        Update: {
                           "archived"?: never,"contact_name"?: string | null,"email"?: string | null,"id"?: string | null,"name"?: string | null,"phone"?: string | null
                         }
                        Relationships: [
                    
                  ]
                },"customers_equipment_v1": {
                  Row: {
                    "archived": boolean | null,"customer_id": string,"id": string,"make": string | null,"model": string | null,"name": string,"serial": string | null,"site_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "customer_equipment_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_equipment_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"customers_open_jobs_v1": {
                  Row: {
                    "customer_id": string,"open_jobs": number | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"customers_site_v1": {
                  Row: {
                    "archived": boolean | null,"city": string | null,"customer_id": string,"id": string,"name": string,"postal_code": string | null,"province": string | null,"street": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "archived"?: never,"city"?: string | null,"customer_id"?: string | null,"id"?: string | null,"name"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null
                         }
                        Update: {
                           "archived"?: never,"city"?: string | null,"customer_id"?: string | null,"id"?: string | null,"name"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "customer_sites_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"customers_vendor_v1": {
                  Row: {
                    "archived": boolean | null,"contact_name": string | null,"email": string | null,"id": string,"kind": string,"name": string,"phone": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "archived"?: never,"contact_name"?: string | null,"email"?: string | null,"id"?: string | null,"kind"?: string | null,"name"?: string | null,"phone"?: string | null
                         }
                        Update: {
                           "archived"?: never,"contact_name"?: string | null,"email"?: string | null,"id"?: string | null,"kind"?: string | null,"name"?: string | null,"phone"?: string | null
                         }
                        Relationships: [
                    
                  ]
                },"foundation_business_v1": {
                  Row: {
                    "city": string | null,"country": string,"legal_name": string | null,"phone": string | null,"postal_code": string | null,"province": string | null,"street": string | null,"tax_number": string | null,"tax_registered": boolean | null
                  }
                  ComputedFields: never
                  Insert: {
                           "city"?: string | null,"country"?: string | null,"legal_name"?: string | null,"phone"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"tax_number"?: string | null,"tax_registered"?: boolean | null
                         }
                        Update: {
                           "city"?: string | null,"country"?: string | null,"legal_name"?: string | null,"phone"?: string | null,"postal_code"?: string | null,"province"?: string | null,"street"?: string | null,"tax_number"?: string | null,"tax_registered"?: boolean | null
                         }
                        Relationships: [
                    
                  ]
                },"foundation_client_v1": {
                  Row: {
                    "currency": string,"id": string,"name": string,"status": string,"time_zone": string
                  }
                  ComputedFields: never
                  Insert: {
                           "currency"?: string | null,"id"?: string | null,"name"?: string | null,"status"?: string | null,"time_zone"?: string | null
                         }
                        Update: {
                           "currency"?: string | null,"id"?: string | null,"name"?: string | null,"status"?: string | null,"time_zone"?: string | null
                         }
                        Relationships: [
                    
                  ]
                },"foundation_permissions": {
                  Row: {
                    "add_on": string | null,"code": string | null,"label": string | null,"office_default": boolean | null,"sort_order": number | null,"tech_default": boolean | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"foundation_person_name_v1": {
                  Row: {
                    "full_name": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                           "full_name"?: string | null,"user_id"?: string | null
                         }
                        Update: {
                           "full_name"?: string | null,"user_id"?: string | null
                         }
                        Relationships: [
                    
                  ]
                },"foundation_user_v1": {
                  Row: {
                    "client_id": string,"email": string,"full_name": string,"id": string,"role": string,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                           "client_id"?: string | null,"email"?: string | null,"full_name"?: string | null,"id"?: string | null,"role"?: string | null,"status"?: string | null
                         }
                        Update: {
                           "client_id"?: string | null,"email"?: string | null,"full_name"?: string | null,"id"?: string | null,"role"?: string | null,"status"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "users_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "users_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "users_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["code"]
    }
                  ]
                },"inventory_buy_v1": {
                  Row: {
                    "cancelled_at": string | null,"cancelled_by": string | null,"description": string | null,"id": string,"item_id": string | null,"job_id": string,"job_number": number,"needed_by": string | null,"note": string | null,"ordered_at": string | null,"ordered_by": string | null,"part_number": string | null,"qty": number,"receive_move_id": string | null,"received_at": string | null,"received_by": string | null,"received_location_id": string | null,"received_location_name": string | null,"requested_at": string,"requested_by": string | null,"requested_by_name": string | null,"status": string,"unit": string,"vendor_id": string | null,"vendor_name": string | null,"what": string | null,"work_order_id": string,"work_order_number": number,"work_order_title": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_cancelled_by_fkey"
      columns: ["cancelled_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_ordered_by_fkey"
      columns: ["ordered_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_job_parts_v1"
      referencedColumns: ["move_id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_move_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_receive_move_id_fkey"
      columns: ["receive_move_id"]
isOneToOne: false
      referencedRelation: "inventory_moves"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_by_fkey"
      columns: ["received_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_received_location_id_fkey"
      columns: ["received_location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_buy_lines_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_item_v1": {
                  Row: {
                    "allocated": number | null,"archived": boolean,"barcode": string | null,"category": string | null,"cost_cents": number | null,"currency": string,"id": string,"location_id": string | null,"location_name": string | null,"low": boolean | null,"name": string,"on_hand": number | null,"part_number": string,"price_cents": number | null,"reorder_level": number,"unit": string,"warning": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "inventory_moves_location_id_fkey"
      columns: ["location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_job_parts_v1": {
                  Row: {
                    "at": string,"checkin_id": string | null,"currency": string,"item_id": string,"job_id": string | null,"kind": string,"location_id": string | null,"location_name": string | null,"move_id": string,"name": string,"needs_review": boolean,"part_number": string,"price_cents": number | null,"qty": number,"unit": string,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "inventory_moves_checkin_id_fkey"
      columns: ["checkin_id"]
isOneToOne: false
      referencedRelation: "job_checkins"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_location_id_fkey"
      columns: ["location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"inventory_move_v1": {
                  Row: {
                    "at": string,"by_user_id": string | null,"id": string,"item_id": string,"job_id": string | null,"kind": string,"location_id": string | null,"needs_review": boolean,"price_cents": number | null,"production_order_id": string | null,"production_order_no": number | null,"qty": number,"reason": string | null,"transfer_id": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_by_user_id_fkey"
      columns: ["by_user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_item_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_item_id_fkey"
      columns: ["item_id"]
isOneToOne: false
      referencedRelation: "inventory_items"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_location_id_fkey"
      columns: ["location_id"]
isOneToOne: false
      referencedRelation: "inventory_locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "inventory_moves_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_checkout_v1": {
                  Row: {
                    "checked_out_at": string,"checkout_id": string,"device_id": string,"job_id": string,"person_name": string | null,"user_id": string,"work_on": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_field_work_v1": {
                  Row: {
                    "at": string | null,"body": string | null,"caption": string | null,"checkin_id": string | null,"entered_by": string | null,"item_id": string | null,"job_id": string | null,"kind": string | null,"minutes": number | null,"needs_review": boolean | null,"problems": (string)[] | null,"reviewed": boolean | null,"storage_path": string | null,"user_id": string | null,"work_on": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"jobs_job_type_v1": {
                  Row: {
                    "archived": boolean | null,"id": string,"name": string,"required_kind_ids": (string)[] | null,"usual_labour_minutes": number | null
                  }
                  ComputedFields: never
                  Insert: {
                           "archived"?: never,"id"?: string | null,"name"?: string | null,"required_kind_ids"?: never,"usual_labour_minutes"?: number | null
                         }
                        Update: {
                           "archived"?: never,"id"?: string | null,"name"?: string | null,"required_kind_ids"?: never,"usual_labour_minutes"?: number | null
                         }
                        Relationships: [
                    
                  ]
                },"jobs_job_v1": {
                  Row: {
                    "created_at": string,"customer_id": string,"done_on": string | null,"due_on": string | null,"equipment_id": string | null,"id": string,"job_type_id": string,"job_type_name": string,"labour_minutes": number | null,"number": number,"quote_id": string | null,"site_id": string,"status": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customer_equipment"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customers_equipment_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_my_checkout_state_v1": {
                  Row: {
                    "checkout_id": string,"job_id": string,"recall_reason": string | null,"recalled_at": string | null,"recalled_on": string | null,"state": string
                  }
                  ComputedFields: never
                  Insert: {
                           "checkout_id"?: string | null,"job_id"?: string | null,"recall_reason"?: string | null,"recalled_at"?: string | null,"recalled_on"?: never,"state"?: string | null
                         }
                        Update: {
                           "checkout_id"?: string | null,"job_id"?: string | null,"recall_reason"?: string | null,"recalled_at"?: string | null,"recalled_on"?: never,"state"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_my_work_order_checkout_state_v1": {
                  Row: {
                    "checkout_id": string,"job_id": string,"number": number,"recall_reason": string | null,"recalled_at": string | null,"recalled_on": string | null,"state": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_work_order_checkout_v1": {
                  Row: {
                    "checked_out_at": string,"checkout_id": string,"device_id": string,"job_id": string,"number": number,"person_name": string | null,"title": string,"user_id": string,"work_on": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_work_order_planning_lines_v1": {
                  Row: {
                    "grp": number | null,"job_id": string,"message": string | null,"n1": number | null,"n2": string | null,"number": number,"out_only": boolean | null,"shows": boolean | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"jobs_work_order_warnings_v1": {
                  Row: {
                    "job_id": string | null,"kind": string | null,"message": string | null,"number": number | null,"position": number | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"manuals_v1": {
                  Row: {
                    "archived_at": string | null,"client_id": string,"created_at": string,"created_by": string | null,"failed_reason": string | null,"id": string,"make": string | null,"model": string | null,"pages": number | null,"status": string,"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                           "archived_at"?: string | null,"client_id"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"failed_reason"?: string | null,"id"?: string | null,"make"?: string | null,"model"?: string | null,"pages"?: number | null,"status"?: string | null,"title"?: string | null,"updated_at"?: string | null
                         }
                        Update: {
                           "archived_at"?: string | null,"client_id"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"failed_reason"?: string | null,"id"?: string | null,"make"?: string | null,"model"?: string | null,"pages"?: number | null,"status"?: string | null,"title"?: string | null,"updated_at"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "manuals_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "manuals_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_order_steps_v1": {
                  Row: {
                    "done_at": string | null,"id": string,"order_id": string,"person_id": string | null,"step_id": string,"warnings": (string)[] | null
                  }
                  ComputedFields: never
                  Insert: {
                           "done_at"?: string | null,"id"?: string | null,"order_id"?: string | null,"person_id"?: string | null,"step_id"?: string | null,"warnings"?: never
                         }
                        Update: {
                           "done_at"?: string | null,"id"?: string | null,"order_id"?: string | null,"person_id"?: string | null,"step_id"?: string | null,"warnings"?: never
                         }
                        Relationships: [
                    {
      foreignKeyName: "mfg_order_steps_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "mfg_orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "mfg_orders_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_order_steps_step_id_fkey"
      columns: ["step_id"]
isOneToOne: false
      referencedRelation: "mfg_routing_steps"
      referencedColumns: ["id"]
    }
                  ]
                },"mfg_orders_v1": {
                  Row: {
                    "created_at": string,"done_at": string | null,"due_on": string | null,"id": string,"job_id": string | null,"job_number": number | null,"number": number,"product_id": string,"product_name": string | null,"product_part_number": string | null,"qty": number,"short_parts": number | null,"started_at": string | null,"status": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "mfg_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mfg_orders_product_id_fkey"
      columns: ["product_id"]
isOneToOne: false
      referencedRelation: "mfg_products"
      referencedColumns: ["id"]
    }
                  ]
                },"money_change_order_v1": {
                  Row: {
                    "answer_by_name": string | null,"answer_how": string | null,"answered_on": string | null,"created_at": string,"currency": string | null,"good_until": string | null,"id": string,"job_id": string,"label": string | null,"number": number,"reason": string | null,"status": string,"title": string,"total_cents": number,"warning": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"created_at"?: string | null,"currency"?: string | null,"good_until"?: string | null,"id"?: string | null,"job_id"?: string | null,"label"?: never,"number"?: number | null,"reason"?: string | null,"status"?: string | null,"title"?: string | null,"total_cents"?: number | null,"warning"?: never
                         }
                        Update: {
                           "answer_by_name"?: string | null,"answer_how"?: string | null,"answered_on"?: string | null,"created_at"?: string | null,"currency"?: string | null,"good_until"?: string | null,"id"?: string | null,"job_id"?: string | null,"label"?: never,"number"?: number | null,"reason"?: string | null,"status"?: string | null,"title"?: string | null,"total_cents"?: number | null,"warning"?: never
                         }
                        Relationships: [
                    {
      foreignKeyName: "money_change_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_change_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_invoice_v1": {
                  Row: {
                    "approved_at": string | null,"approved_by": string | null,"balance_cents": number | null,"created_at": string,"currency": string,"customer_id": string,"customer_name": string | null,"due_on": string | null,"id": string,"is_final": boolean | null,"issued_on": string | null,"job_id": string | null,"job_number": number | null,"kind": string,"note": string | null,"number": number | null,"overdue": boolean | null,"paid": boolean | null,"paid_cents": number | null,"percent": number | null,"sequence": number | null,"status": string,"subtotal_cents": number,"tax_cents": number,"tax_name": string,"tax_rate_percent": number,"total_cents": number,"void_reason": string | null,"voided_at": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_job_agreed_v1": {
                  Row: {
                    "agreed_cents": number | null,"change_orders_cents": number | null,"currency": string | null,"job_id": string | null,"quote_id": string,"quote_number": string | null,"quote_total_cents": number,"words": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_job_billing_v1": {
                  Row: {
                    "agreed_cents": number | null,"billed_cents": number | null,"can_add_steps": boolean | null,"currency": string | null,"deposit_invoice_id": string | null,"deposit_number": number | null,"deposit_status": string | null,"estimate_cents": number | null,"final_invoice_id": string | null,"final_made": boolean | null,"final_number": number | null,"final_status": string | null,"job_id": string | null,"job_status": string | null,"left_cents": number | null,"open_draft": string | null,"progress_count": number | null,"quote_id": string | null,"quote_label": string | null,"set_price": boolean | null,"style": string | null,"warning": string | null,"words": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"money_job_invoice_v1": {
                  Row: {
                    "balance_cents": number | null,"currency": string,"invoice_id": string,"job_id": string | null,"number": number | null,"overdue": boolean | null,"paid": boolean | null,"status": string,"total_cents": number
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_invoices_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_quote_v1": {
                  Row: {
                    "answer_by_name": string | null,"answer_how": string | null,"answered_on": string | null,"approved_at": string | null,"approved_by": string | null,"copied_from": string | null,"created_at": string,"currency": string | null,"customer_id": string | null,"customer_name": string | null,"equipment_id": string | null,"estimate_cents": number | null,"good_until": string | null,"hourly_rate_cents": number | null,"id": string,"job_id": string | null,"job_number": number | null,"job_type_id": string | null,"label": string | null,"notes": string | null,"number": number,"site_id": string | null,"status": string,"style": string,"title": string,"total_cents": number,"warning": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_approved_by_fkey"
      columns: ["approved_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_job_agreed_v1"
      referencedColumns: ["quote_id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_quote_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_copied_from_fkey"
      columns: ["copied_from"]
isOneToOne: false
      referencedRelation: "money_quotes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customer_equipment"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_equipment_id_fkey"
      columns: ["equipment_id"]
isOneToOne: false
      referencedRelation: "customers_equipment_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"money_quoted_vs_actual_v1": {
                  Row: {
                    "actual_cents": number | null,"actual_cost_cents": number | null,"actual_hours": number | null,"currency": string | null,"difference_cents": number | null,"estimate_cents": number | null,"job_id": string | null,"kind": string | null,"position": number | null,"quoted_cents": number | null,"quoted_hours": number | null,"time_and_materials": boolean | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "money_quotes_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"people_certification_kind_v1": {
                  Row: {
                    "archived": boolean | null,"id": string,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                           "archived"?: never,"id"?: string | null,"name"?: string | null
                         }
                        Update: {
                           "archived"?: never,"id"?: string | null,"name"?: string | null
                         }
                        Relationships: [
                    
                  ]
                },"people_certification_v1": {
                  Row: {
                    "archived": boolean | null,"expires_on": string | null,"issued_on": string,"kind_id": string,"kind_name": string,"user_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "person_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "certification_kinds"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_kind_id_fkey"
      columns: ["kind_id"]
isOneToOne: false
      referencedRelation: "people_certification_kind_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "person_certifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    }
                  ]
                },"scheduling_assignment_v1": {
                  Row: {
                    "customer_id": string,"expected_minutes": number | null,"job_id": string,"job_number": number,"job_status": string,"job_type_id": string,"job_type_name": string,"person_name": string | null,"problems": (string)[] | null,"site_id": string,"start_time": string | null,"user_id": string,"usual_labour_minutes": number | null,"work_on": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"scheduling_assignment_v2": {
                  Row: {
                    "checked_out": boolean | null,"checked_out_by": string | null,"checked_out_by_name": string | null,"customer_id": string,"expected_minutes": number | null,"job_id": string,"job_number": number,"job_status": string,"job_type_id": string,"job_type_name": string,"person_name": string | null,"problems": (string)[] | null,"site_id": string,"start_time": string | null,"user_id": string,"usual_labour_minutes": number | null,"work_on": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_job_id_fkey"
      columns: ["job_id"]
isOneToOne: true
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    }
                  ]
                },"scheduling_work_order_people_v1": {
                  Row: {
                    "assigned_at": string,"assigned_by": string | null,"person_name": string | null,"role": string,"user_id": string,"work_order_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"scheduling_work_order_v1": {
                  Row: {
                    "checked_out": boolean | null,"checked_out_by": string | null,"checked_out_by_name": string | null,"crew_ids": (string)[] | null,"crew_names": (string)[] | null,"customer_id": string,"expected_minutes": number | null,"job_id": string,"job_number": number,"job_status": string,"job_type_id": string,"job_type_name": string,"kind": string,"number": number,"overlap_warnings": (string)[] | null,"planning_warnings": (string)[] | null,"required_kind_ids": (string)[] | null,"site_id": string,"start_time": string | null,"status": string,"supervisor_id": string | null,"supervisor_name": string | null,"title": string,"vendor_id": string | null,"vendor_name": string | null,"warnings": (string)[] | null,"work_on": string | null,"work_order_id": string
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "job_checkouts_user_id_fkey"
      columns: ["checked_out_by"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["supervisor_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["supervisor_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_order_people_user_id_fkey"
      columns: ["supervisor_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    }
                  ]
                },"stations_live_v1": {
                  Row: {
                    "client_id": string,"person_id": string | null,"person_name": string | null,"received_at": string,"started_at": string,"station_id": string,"station_name": string,"warnings": (string)[] | null,"work_order_code": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_station_id_fkey"
      columns: ["station_id"]
isOneToOne: false
      referencedRelation: "stations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"stations_scans_v1": {
                  Row: {
                    "action": string,"badge_code": string,"client_id": string,"person_id": string | null,"person_name": string | null,"received_at": string,"result": string,"scan_id": string,"scanned_at": string,"station_id": string,"station_name": string,"warnings": (string)[] | null,"work_order_code": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_station_id_fkey"
      columns: ["station_id"]
isOneToOne: false
      referencedRelation: "stations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"stations_work_order_scans_v1": {
                  Row: {
                    "action": string,"badge_code": string,"client_id": string,"person_id": string | null,"person_name": string | null,"received_at": string,"result": string,"scan_id": string,"scanned_at": string,"station_id": string,"station_name": string,"warnings": (string)[] | null,"work_order_code": string | null,"work_order_id": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "clients"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "foundation_client_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_person_name_v1"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "foundation_user_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "users"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_station_id_fkey"
      columns: ["station_id"]
isOneToOne: false
      referencedRelation: "stations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "jobs_work_order_planning_lines_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "scheduling_work_order_v1"
      referencedColumns: ["work_order_id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_order_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scans_work_order_id_fkey"
      columns: ["work_order_id"]
isOneToOne: false
      referencedRelation: "work_orders"
      referencedColumns: ["id"]
    }
                  ]
                },"work_order_v1": {
                  Row: {
                    "change_order_id": string | null,"created_at": string,"customer_id": string,"expected_minutes": number | null,"id": string,"job_id": string,"job_number": number,"job_type_id": string,"kind": string,"notes": string | null,"number": number,"required_kind_ids": (string)[] | null,"site_id": string,"start_time": string | null,"status": string,"title": string,"vendor_id": string | null,"vendor_quote_good_until": string | null,"work_on": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_customer_id_fkey"
      columns: ["customer_id"]
isOneToOne: false
      referencedRelation: "customers_customer_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "job_types"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_job_type_id_fkey"
      columns: ["job_type_id"]
isOneToOne: false
      referencedRelation: "jobs_job_type_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customer_sites"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "jobs_site_id_fkey"
      columns: ["site_id"]
isOneToOne: false
      referencedRelation: "customers_site_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_job_id_fkey"
      columns: ["job_id"]
isOneToOne: false
      referencedRelation: "jobs_job_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "customers_vendor_v1"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "work_orders_vendor_id_fkey"
      columns: ["vendor_id"]
isOneToOne: false
      referencedRelation: "vendors"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Functions: {
            "ai_approve_all":
{ Args: { "agent_log_id": string }; Returns: {
              "scheduled": number,"stale": number
            }[]
                           },
"ai_approve_suggestion":
{ Args: { "id": string }; Returns: {
              "message": string,"status": string
            }[]
                           },
"ai_booked_minutes":
{ Args: { "expected_minutes": number,"start_time": string,"usual_minutes": number }; Returns: number
                           },
"ai_check_ask":
{ Args: Record<PropertyKey, never>; Returns: {
              "client_id": string,"left_cents": number,"role": string,"user_id": string
            }[]
                           },
"ai_cost_cents":
{ Args: { "input_tokens": number,"model": string,"output_tokens": number }; Returns: number
                           },
"ai_date_words":
{ Args: { "d": string }; Returns: string
                           },
"ai_decide_one":
{ Args: { "s": Omit<Database["public"]['Tables']["ai_suggestions"]['Row'], Database["public"]['Tables']["ai_suggestions"]['ComputedFields']>,"who": Omit<Database["public"]['Tables']["users"]['Row'], Database["public"]['Tables']["users"]['ComputedFields']> }; Returns: string
                           },
"ai_hold_query":
{ Args: { "sql": string,"user_id": string }; Returns: string
                           },
"ai_log_question":
{ Args: { "answer": string,"client_id": string,"input_tokens": number,"model": string,"output_tokens": number,"question": string,"reason": string,"row_count": number,"sql": string,"status": string,"user_id": string }; Returns: string
                           },
"ai_minute_of":
{ Args: { "t": string }; Returns: number
                           },
"ai_my_usage":
{ Args: Record<PropertyKey, never>; Returns: {
              "allowance_cents": number,"left_cents": number,"questions": number,"resets_on": string,"used_cents": number
            }[]
                           },
"ai_pick_problem":
{ Args: { "client_id": string,"job_id": string,"minutes": number,"start_time": string,"user_id": string,"work_on": string }; Returns: string
                           },
"ai_require_approver":
{ Args: { "books": boolean }; Returns: {
              "client_id": string,
"created_at": string,
"email": string,
"full_name": string,
"id": string,
"role": string,
"status": string
            }
                          SetofOptions: {
        from: "*"
        to: "users"
        isOneToOne: true
        isSetofReturn: false
      } },
"ai_require_person":
{ Args: Record<PropertyKey, never>; Returns: {
              "client_id": string,
"created_at": string,
"email": string,
"full_name": string,
"id": string,
"role": string,
"status": string
            }
                          SetofOptions: {
        from: "*"
        to: "users"
        isOneToOne: true
        isSetofReturn: false
      } },
"ai_require_scheduler":
{ Args: Record<PropertyKey, never>; Returns: {
              "client_id": string,
"created_at": string,
"email": string,
"full_name": string,
"id": string,
"role": string,
"status": string
            }
                          SetofOptions: {
        from: "*"
        to: "users"
        isOneToOne: true
        isSetofReturn: false
      } },
"ai_run_query":
{ Args: { "ticket": string }; Returns: Json
                           },
"ai_save_suggestions":
{ Args: { "client_id": string,"input_tokens": number,"model": string,"output_tokens": number,"picks": Json,"service_dropped"?: number,"service_reasons"?: (string)[],"status": string,"user_id": string }; Returns: {
              "agent_log_id": string,"dropped": number,"saved": number
            }[]
                           },
"ai_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"ai_skip_suggestion":
{ Args: { "id": string }; Returns: undefined
                           },
"ai_suggest_context":
{ Args: { "days": number }; Returns: Json
                           },
"ai_suggestion_warnings":
{ Args: { "agent_log_id": string }; Returns: {
              "suggestion_id": string,"warning": string
            }[]
                           },
"ai_usage_by_person":
{ Args: Record<PropertyKey, never>; Returns: {
              "cost_cents": number,"full_name": string,"questions": number,"user_id": string
            }[]
                           },
"ai_usage_facts":
{ Args: { "client_id": string }; Returns: {
              "allowance_cents": number,"month": string,"questions": number,"resets_on": string,"used_cents": number
            }[]
                           },
"ai_work_day_end":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"ai_work_day_start":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"ai_work_days":
{ Args: { "client_id": string,"n": number }; Returns: string[]
                           },
"backoffice_directory_write":
{ Args: { "action": string,"args"?: Json }; Returns: Json
                           },
"customers_add_customer":
{ Args: { "city": string,"contact_name": string,"email": string,"name": string,"notes": string,"phone": string,"postal_code": string,"province": string,"site_name": string,"site_notes": string,"street": string }; Returns: string
                           },
"customers_address_problems":
{ Args: { "postal_code": string,"province": string }; Returns: (string)[]
                           },
"customers_caller_can_change":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"customers_check_place":
{ Args: { "customer_id": string,"equipment_id": string,"site_id": string }; Returns: undefined
                           },
"customers_check_vendor":
{ Args: { "client_id": string,"vendor_id": string }; Returns: undefined
                           },
"customers_delete":
{ Args: { "id": string,"what": string }; Returns: undefined
                           },
"customers_email_ok":
{ Args: { "email": string }; Returns: boolean
                           },
"customers_end":
{ Args: { "name": string }; Returns: string
                           },
"customers_has_history":
{ Args: { "row_id": string,"target": unknown }; Returns: boolean
                           },
"customers_import":
{ Args: { "rows": Json,"save": boolean }; Returns: {
              "customer": string,"line": number,"problems": (string)[],"site": string
            }[]
                           },
"customers_import_equipment":
{ Args: { "rows": Json,"save": boolean }; Returns: {
              "customer": string,"equipment": string,"line": number,"problems": (string)[],"site": string
            }[]
                           },
"customers_name_ok":
{ Args: { "v": string }; Returns: boolean
                           },
"customers_phone_ok":
{ Args: { "v": string }; Returns: boolean
                           },
"customers_require_changer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"customers_require_vendor_changer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"customers_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"customers_tidy_postal":
{ Args: { "value": string }; Returns: string
                           },
"customers_vendor_private":
{ Args: Record<PropertyKey, never>; Returns: {
              "account_number": string,"id": string,"notes": string,"payment_terms": string
            }[]
                           },
"directory_lookup":
{ Args: { "email": string }; Returns: {
              "api_url": string,"public_key": string,"status": string
            }[]
                           },
"foundation_add_invited_user":
{ Args: { "auth_id": string,"client_id": string,"email": string,"full_name": string,"role": string }; Returns: undefined
                           },
"foundation_add_invited_user_within_plan":
{ Args: { "auth_id": string,"client_id": string,"email": string,"full_name": string,"role": string }; Returns: undefined
                           } |
{ Args: { "auth_id": string,"by_user_id": string,"client_id": string,"email": string,"full_name": string,"role": string }; Returns: undefined
                           },
"foundation_audit_rule":
{ Args: { "table_name": string }; Returns: string
                           },
"foundation_auth_facts":
{ Args: { "auth_id": string }; Returns: {
              "email": string,"has_signed_in": boolean
            }[]
                           },
"foundation_caller_can":
{ Args: { "permission": string }; Returns: boolean
                           },
"foundation_caller_is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_caller_is_office":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_caller_is_owner":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_caller_is_person":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_cancel_invite_refusal":
{ Args: { "client_id": string,"user_id": string }; Returns: string
                           },
"foundation_check_new_person":
{ Args: { "auth_id": string,"email": string }; Returns: undefined
                           },
"foundation_claim_overages":
{ Args: { "p_limit": number }; Returns: {
              "at": string,
"by_user_id": string | null,
"client_id": string,
"email_claimed_at": string | null,
"emailed_at": string | null,
"id": string,
"people_count": number,
"person_id": string | null,
"plan_max_people": number
            }[]
                          SetofOptions: {
        from: "*"
        to: "foundation_plan_overages"
        isOneToOne: false
        isSetofReturn: true
      } },
"foundation_client_is_owner":
{ Args: { "auth_id": string }; Returns: {
              "client_id": string,"is_owner": boolean
            }[]
                           },
"foundation_client_today":
{ Args: Record<PropertyKey, never>; Returns: string
                           } |
{ Args: { "client_id": string }; Returns: string
                           },
"foundation_create_client_rows":
{ Args: { "client_name": string,"owner_auth_id": string,"owner_email": string,"owner_full_name": string,"plan_code": string,"time_zone": string }; Returns: string
                           },
"foundation_current_client_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_current_role":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_details_missing":
{ Args: { "c": Omit<Database["public"]['Tables']["clients"]['Row'], Database["public"]['Tables']["clients"]['ComputedFields']> }; Returns: (string)[]
                           },
"foundation_is_our_side":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_is_time_zone":
{ Args: { "zone": string }; Returns: boolean
                           },
"foundation_lock_people":
{ Args: { "client_id": string }; Returns: undefined
                           },
"foundation_mark_module_built":
{ Args: { "code": string }; Returns: undefined
                           },
"foundation_menu_admin_client":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_menu_person_role":
{ Args: { "client_id": string,"user_id": string }; Returns: string
                           },
"foundation_module_is_on":
{ Args: { "module": string }; Returns: boolean
                           },
"foundation_money_refusal":
{ Args: { "client_id": string,"user_id": string }; Returns: string
                           },
"foundation_my_modules":
{ Args: Record<PropertyKey, never>; Returns: {
              "code": string,"core": boolean,"in_menu": boolean,"name": string
            }[]
                           },
"foundation_my_status":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_permission_code":
{ Args: { "permission": string }; Returns: string
                           },
"foundation_person_admin_client":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_person_can":
{ Args: { "client_id": string,"permission": string,"user_id": string }; Returns: boolean
                           },
"foundation_person_in_business":
{ Args: { "client_id": string,"user_id": string }; Returns: {
              "email": string,"full_name": string,"status": string
            }[]
                           },
"foundation_person_menu":
{ Args: { "user_id": string }; Returns: {
              "changeable": boolean,"choice": boolean,"module_code": string,"name": string,"reason": string,"role_default": boolean,"shown": boolean
            }[]
                           },
"foundation_person_permissions":
{ Args: { "user_id": string }; Returns: {
              "allowed": boolean,"changeable": boolean,"choice": boolean,"label": string,"permission": string,"reason": string,"role_default": boolean
            }[]
                           },
"foundation_plan_over_sentence":
{ Args: { "client_id"?: string }; Returns: string
                           },
"foundation_plan_refusal":
{ Args: { "client_id": string }; Returns: string
                           },
"foundation_protect_table":
{ Args: { "target": unknown }; Returns: undefined
                           },
"foundation_provinces":
{ Args: Record<PropertyKey, never>; Returns: {
              "code": string,"name": string
            }[]
                           },
"foundation_record_plan_overage":
{ Args: { "by_user_id": string,"client_id": string,"person_id": string }; Returns: boolean
                           },
"foundation_register_module":
{ Args: { "code": string,"core": boolean,"name": string,"requires": (string)[] }; Returns: undefined
                           },
"foundation_register_setup_step":
{ Args: { "add_on": boolean,"after": (string)[],"module": string,"required": boolean,"screen": string,"title": string }; Returns: undefined
                           },
"foundation_request_is_app":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_reset_person_menu":
{ Args: { "user_id": string }; Returns: undefined
                           },
"foundation_rows_pointing_at_user":
{ Args: { "auth_id": string }; Returns: number
                           },
"foundation_set_person_menu":
{ Args: { "module_code": string,"shown": boolean,"user_id": string }; Returns: undefined
                           },
"foundation_set_person_permission":
{ Args: { "is_on": boolean,"permission": string,"user_id": string }; Returns: undefined
                           },
"foundation_set_person_role":
{ Args: { "role": string,"user_id": string }; Returns: undefined
                           },
"foundation_set_person_status":
{ Args: { "status": string,"user_id": string }; Returns: string
                           },
"foundation_set_role_permission":
{ Args: { "is_on": boolean,"permission": string,"role": string }; Returns: undefined
                           },
"foundation_setup_overview":
{ Args: Record<PropertyKey, never>; Returns: {
              "add_on": boolean,"after": (string)[],"can_start": boolean,"done": boolean,"missing": (string)[],"module": string,"required": boolean,"screen": string,"step_no": number,"title": string
            }[]
                           },
"foundation_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"foundation_turn_module_off":
{ Args: { "client_id": string,"module": string }; Returns: undefined
                           },
"foundation_turn_module_on":
{ Args: { "client_id": string,"module": string }; Returns: undefined
                           },
"foundation_undo_create_client":
{ Args: { "client_id": string }; Returns: undefined
                           },
"foundation_undo_invited_user":
{ Args: { "auth_id": string }; Returns: undefined
                           },
"foundation_undo_plan_overage":
{ Args: { "person_id": string }; Returns: undefined
                           },
"foundation_write_for_device":
{ Args: { "client_id": string }; Returns: undefined
                           },
"inventory_allocate":
{ Args: { "item_id": string,"job_id": string,"location_id": string,"qty": number }; Returns: string
                           },
"inventory_allocate_work_order":
{ Args: { "item_id": string,"location_id": string,"qty": number,"work_order_id": string }; Returns: string
                           },
"inventory_apply_checkin":
{ Args: { "checkin_id": string,"job_id": string,"lines": Json,"outcome": string }; Returns: undefined
                           },
"inventory_apply_work_order_checkin":
{ Args: { "checkin_id": string,"lines": Json,"outcome": string,"work_order_id": string }; Returns: undefined
                           },
"inventory_buy_can_request":
{ Args: { "work_order_id": string }; Returns: boolean
                           },
"inventory_buy_cancel":
{ Args: { "line_id": string }; Returns: undefined
                           },
"inventory_buy_check_buyer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"inventory_buy_open_line":
{ Args: { "line_id": string }; Returns: {
              "cancelled_at": string | null,
"cancelled_by": string | null,
"client_id": string,
"description": string | null,
"id": string,
"item_id": string | null,
"needed_by": string | null,
"note": string | null,
"ordered_at": string | null,
"ordered_by": string | null,
"qty": number,
"receive_move_id": string | null,
"received_at": string | null,
"received_by": string | null,
"received_location_id": string | null,
"requested_at": string,
"requested_by": string | null,
"status": string,
"unit": string,
"vendor_id": string | null,
"work_order_id": string
            }
                          SetofOptions: {
        from: "*"
        to: "inventory_buy_lines"
        isOneToOne: true
        isSetofReturn: false
      } },
"inventory_buy_order":
{ Args: { "line_id": string,"vendor_id": string }; Returns: undefined
                           },
"inventory_buy_receive":
{ Args: { "line_id": string,"location_id": string,"qty": number }; Returns: undefined
                           },
"inventory_buy_request":
{ Args: { "description": string,"item_id": string,"needed_by": string,"note": string,"qty": number,"unit": string,"work_order_id": string }; Returns: string
                           },
"inventory_buy_work_order":
{ Args: { "client_id": string,"work_order_id": string }; Returns: string
                           },
"inventory_caller_is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"inventory_caller_is_office":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"inventory_caller_sees_cost":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"inventory_caller_sees_prices":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"inventory_check_on_hand":
{ Args: { "client_id": string,"i": Omit<Database["public"]['Tables']["inventory_items"]['Row'], Database["public"]['Tables']["inventory_items"]['ComputedFields']>,"location_id": string,"qty": number }; Returns: undefined
                           },
"inventory_check_qty":
{ Args: { "i": Omit<Database["public"]['Tables']["inventory_items"]['Row'], Database["public"]['Tables']["inventory_items"]['ComputedFields']>,"qty": number }; Returns: undefined
                           },
"inventory_check_stock":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"inventory_checkin_start":
{ Args: { "lines": Json,"outcome": string }; Returns: boolean
                           },
"inventory_checkin_work_order":
{ Args: { "checkin_id": string,"job_id": string,"lines": Json,"me": string,"outcome": string,"work_order_id": string }; Returns: undefined
                           },
"inventory_first_work_order":
{ Args: { "job_id": string }; Returns: string
                           },
"inventory_import":
{ Args: { "rows": Json,"save": boolean }; Returns: {
              "line": number,"name": string,"part_number": string,"problems": (string)[]
            }[]
                           },
"inventory_import_cents":
{ Args: { "t": string }; Returns: number
                           },
"inventory_import_money":
{ Args: { "t": string }; Returns: number
                           },
"inventory_import_number":
{ Args: { "t": string }; Returns: number
                           },
"inventory_job_allocation":
{ Args: { "client_id": string,"item_id": string,"job_id": string }; Returns: {
              "location_id": string,"qty": number
            }[]
                           },
"inventory_job_location":
{ Args: { "client_id": string,"item_id": string,"job_id": string }; Returns: string
                           },
"inventory_move_stock":
{ Args: { "from_location_id": string,"item_id": string,"note"?: string,"qty": number,"to_location_id": string }; Returns: string
                           },
"inventory_office_job":
{ Args: { "client_id": string,"job_id": string }; Returns: string
                           },
"inventory_office_work_order":
{ Args: { "client_id": string,"work_order_id": string }; Returns: Record<string, unknown>
                           },
"inventory_on_hand":
{ Args: { "client_id": string,"item_id": string,"location_id": string }; Returns: number
                           },
"inventory_own_item":
{ Args: { "client_id": string,"item_id": string }; Returns: {
              "archived": boolean,
"barcode": string | null,
"category": string | null,
"client_id": string,
"cost_cents": number,
"created_at": string,
"currency": string,
"id": string,
"name": string,
"part_number": string,
"price_cents": number,
"reorder_level": number,
"unit": string,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "inventory_items"
        isOneToOne: true
        isSetofReturn: false
      } },
"inventory_packet_parts":
{ Args: { "job_id": string }; Returns: Json
                           },
"inventory_packet_work_order_parts":
{ Args: { "work_order_id": string }; Returns: Json
                           },
"inventory_part_stock":
{ Args: { "client_id": string,"item_ids": (string)[] }; Returns: {
              "item_id": string,"on_hand": number
            }[]
                           },
"inventory_parts_for_packet":
{ Args: { "client_id": string,"work_order_id": string }; Returns: Json
                           },
"inventory_pick_location":
{ Args: { "client_id": string,"item_id": string,"job_id": string,"location_id": string }; Returns: string
                           },
"inventory_production_finish":
{ Args: { "lines": Json,"made_item_id": string,"made_qty": number,"order_id": string,"order_no": number,"to_location_id"?: string }; Returns: undefined
                           },
"inventory_production_totals":
{ Args: { "lines": Json }; Returns: {
              "item_id": string,"qty": number
            }[]
                           },
"inventory_qty_words":
{ Args: { "q": number }; Returns: string
                           },
"inventory_require_on":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"inventory_return":
{ Args: { "item_id": string,"job_id": string,"qty": number }; Returns: undefined
                           },
"inventory_return_work_order":
{ Args: { "item_id": string,"qty": number,"work_order_id": string }; Returns: undefined
                           },
"inventory_set_techs_see_prices":
{ Args: { "see": boolean }; Returns: boolean
                           },
"inventory_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"inventory_shelf_sentence":
{ Args: { "client_id": string,"item_id": string,"location_id": string }; Returns: string
                           },
"inventory_shelf_words":
{ Args: { "item_id": string,"location_id"?: string }; Returns: string
                           },
"inventory_techs_see_prices":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"inventory_use":
{ Args: { "job_id": string,"lines": Json }; Returns: undefined
                           },
"inventory_use_work_order":
{ Args: { "lines": Json,"work_order_id": string }; Returns: undefined
                           },
"inventory_work_order_allocation":
{ Args: { "client_id": string,"item_id": string,"work_order_id": string }; Returns: {
              "location_id": string,"qty": number
            }[]
                           },
"inventory_work_order_job":
{ Args: { "client_id": string,"work_order_id": string }; Returns: string
                           },
"jobs_add_change_order_work_orders":
{ Args: { "change_order_id": string,"job_id": string,"work_orders": Json }; Returns: Json
                           },
"jobs_add_listed_work_orders":
{ Args: { "change_order_id": string,"client_id": string,"job_id": string,"skip": number,"work_orders": Json }; Returns: Json
                           },
"jobs_add_quoted_permits":
{ Args: { "job_id": string,"permits": Json }; Returns: Json
                           },
"jobs_caller_can_book":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_caller_can_change":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_caller_has_jobs":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_caller_is_office":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_caller_sees_cost":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_caller_sees_job_work":
{ Args: { "job_id": string }; Returns: boolean
                           },
"jobs_caller_sees_work_order":
{ Args: { "work_order_id": string }; Returns: boolean
                           },
"jobs_cancel":
{ Args: { "job_id": string,"reason": string }; Returns: undefined
                           },
"jobs_cancel_work_order":
{ Args: { "work_order_id": string }; Returns: undefined
                           },
"jobs_cert_check":
{ Args: { "on_day": string,"work_order_id": string }; Returns: {
              "message": string,"named": boolean,"pos": number,"user_id": string
            }[]
                           },
"jobs_cert_warning":
{ Args: { "job_id": string,"on_day": string,"person_name": string }; Returns: string
                           },
"jobs_cert_words":
{ Args: { "on_day": string,"prefixed": boolean,"work_order_id": string }; Returns: (string)[]
                           },
"jobs_check_in":
{ Args: { "checkin": Json }; Returns: Json
                           },
"jobs_check_out":
{ Args: { "device_id": string,"job_id": string }; Returns: Json
                           },
"jobs_check_out_work_order":
{ Args: { "device_id": string,"work_order_id": string }; Returns: Json
                           },
"jobs_checkin_work_order":
{ Args: { "checkin_id": string }; Returns: string
                           },
"jobs_day_minutes":
{ Args: { "client": string,"day": string,"person": string,"skip": (string)[] }; Returns: number
                           },
"jobs_day_words":
{ Args: { "day": string,"person_name": string }; Returns: string
                           },
"jobs_document_file_exists":
{ Args: { "path": string }; Returns: boolean
                           },
"jobs_keep_cert_names":
{ Args: { "checkin_id": string,"checkout_id": string,"client_id": string,"job_id": string,"on_day": string,"source": string,"work_order_id": string }; Returns: undefined
                           },
"jobs_make_job_from_quote":
{ Args: { "customer_id": string,"description": string,"due_on": string,"equipment_id": string,"job_type_id": string,"quote_id": string,"site_id": string,"work_orders": Json }; Returns: Json
                           },
"jobs_mark_done":
{ Args: { "done_on": string,"job_id": string,"labour_minutes": number,"note": string }; Returns: undefined
                           },
"jobs_mark_recalled":
{ Args: { "job_id": string,"reason": string }; Returns: undefined
                           },
"jobs_mark_scheduled":
{ Args: { "job_id": string }; Returns: undefined
                           },
"jobs_mark_unscheduled":
{ Args: { "job_id": string }; Returns: undefined
                           },
"jobs_mark_work_order_done":
{ Args: { "work_order_id": string }; Returns: undefined
                           },
"jobs_mark_work_order_recalled":
{ Args: { "reason": string,"work_order_id": string }; Returns: undefined
                           },
"jobs_move_to_work_orders":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"jobs_open_or_scheduled":
{ Args: { "job_id": string }; Returns: {
              "cancel_reason": string | null,
"client_id": string,
"created_at": string,
"created_by": string | null,
"customer_id": string,
"description": string,
"done_by": string | null,
"done_note": string | null,
"done_on": string | null,
"done_warnings": (string)[],
"due_on": string | null,
"equipment_id": string | null,
"id": string,
"job_type_id": string,
"labour_minutes": number | null,
"number": number,
"quote_id": string | null,
"site_id": string,
"status": string,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "jobs"
        isOneToOne: true
        isSetofReturn: false
      } },
"jobs_out_message":
{ Args: { "job_id": string }; Returns: string
                           },
"jobs_packet_with_planning":
{ Args: { "packet": Json,"work_order_id": string }; Returns: Json
                           },
"jobs_planning_warnings_for":
{ Args: { "as_out": boolean,"work_order_id": string }; Returns: (string)[]
                           },
"jobs_problem_words":
{ Args: { "expires_on": string,"kind_name": string,"problem": string,"valid_from": string }; Returns: string
                           },
"jobs_quote_caller":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"jobs_require_changer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"jobs_require_person":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"jobs_review_field_work":
{ Args: { "checkin_id": string,"note": string }; Returns: undefined
                           },
"jobs_save_job_type":
{ Args: { "job_type_id": string,"kind_ids": (string)[],"name": string,"usual_labour_minutes": number }; Returns: string
                           },
"jobs_save_permit":
{ Args: { "cost_cents": number,"issued_by": string,"job_id": string,"kind": string,"notes": string,"number": string,"permit_id": string,"status": string,"valid_from": string,"valid_to": string,"work_order_ids": (string)[] }; Returns: string
                           },
"jobs_save_work_order":
{ Args: { "expected_minutes": number,"job_id": string,"kind_ids": (string)[],"notes": string,"start_time": string,"title": string,"work_on": string,"work_order_id": string }; Returns: string
                           },
"jobs_save_work_order_plan":
{ Args: { "expected_minutes": number,"job_id": string,"kind": string,"kind_ids": (string)[],"notes": string,"start_time": string,"title": string,"waits_for_ids": (string)[],"work_on": string,"work_order_id": string }; Returns: string
                           } |
{ Args: { "expected_minutes": number,"job_id": string,"kind": string,"kind_ids": (string)[],"notes": string,"start_time": string,"title": string,"vendor_cost_cents": number,"vendor_id": string,"vendor_quote_good_until": string,"waits_for_ids": (string)[],"work_on": string,"work_order_id": string }; Returns: string
                           },
"jobs_set_time_per_person_on":
{ Args: { "is_on": boolean }; Returns: undefined
                           },
"jobs_set_waits_for":
{ Args: { "waits_for_ids": (string)[],"work_order_id": string }; Returns: undefined
                           },
"jobs_set_work_order_kind":
{ Args: { "kind": string,"work_order_id": string }; Returns: undefined
                           },
"jobs_set_work_order_vendor":
{ Args: { "good_until": string,"vendor_id": string,"work_order_id": string }; Returns: undefined
                           },
"jobs_set_work_order_vendor_cost":
{ Args: { "cost_cents": number,"work_order_id": string }; Returns: undefined
                           },
"jobs_set_work_orders_on":
{ Args: { "is_on": boolean }; Returns: undefined
                           },
"jobs_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"jobs_time_per_person_on":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"jobs_work_order_has_people":
{ Args: { "work_order_id": string }; Returns: boolean
                           },
"jobs_work_order_out_message":
{ Args: { "work_order_id": string }; Returns: string
                           },
"jobs_work_order_planning_warnings":
{ Args: { "work_order_id": string }; Returns: (string)[]
                           },
"jobs_work_order_status_follow":
{ Args: { "work_order_id": string }; Returns: undefined
                           },
"jobs_work_order_status_for":
{ Args: { "job_status": string }; Returns: string
                           },
"jobs_work_orders_on":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"manuals_add":
{ Args: { "file_bytes": number,"file_name": string,"make": string,"model": string,"title": string }; Returns: string
                           },
"manuals_check_can_change":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"manuals_mark_failed":
{ Args: { "manual_id": string,"reason": string }; Returns: undefined
                           },
"manuals_query_words":
{ Args: { "q": string }; Returns: (unknown)[]
                           },
"manuals_save_pages":
{ Args: { "manual_id": string,"pages": (string)[] }; Returns: string
                           },
"manuals_search":
{ Args: { "max"?: number,"q": string }; Returns: {
              "body": string,"make": string,"manual_id": string,"model": string,"page": number,"rank": number,"snippet": string,"title": string
            }[]
                           },
"manuals_set_archived":
{ Args: { "archived": boolean,"manual_id": string }; Returns: undefined
                           },
"manuals_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"manuals_word":
{ Args: { "what": string }; Returns: string
                           },
"manufacturing_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"mfg_cancel_order":
{ Args: { "order_id": string }; Returns: undefined
                           },
"mfg_cert_in":
{ Args: { "client": string,"kind": string }; Returns: boolean
                           },
"mfg_check_rows":
{ Args: { "client": string,"order_id": string }; Returns: {
              "in_stock": number,"needed": number,"part_id": string,"part_name": string,"part_number": string,"short": number,"unit": string
            }[]
                           },
"mfg_direct_app_write":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"mfg_explode":
{ Args: { "client": string,"product": string,"qty": number }; Returns: {
              "needed": number,"part_id": string
            }[]
                           },
"mfg_finish_order":
{ Args: { "order_id": string }; Returns: (string)[]
                           },
"mfg_hidden_warning":
{ Args: { "warning": string }; Returns: string
                           },
"mfg_job_in":
{ Args: { "client": string,"job": string }; Returns: boolean
                           },
"mfg_levels_down":
{ Args: { "client": string,"product": string }; Returns: number
                           },
"mfg_levels_up":
{ Args: { "client": string,"product": string }; Returns: number
                           },
"mfg_makes_loop":
{ Args: { "client": string,"part": string,"product": string }; Returns: boolean
                           },
"mfg_mark_step_done":
{ Args: { "order_step_id": string }; Returns: (string)[]
                           },
"mfg_material_check":
{ Args: { "order_id": string }; Returns: {
              "in_stock": number,"needed": number,"part_id": string,"part_name": string,"part_number": string,"short": number,"unit": string
            }[]
                           },
"mfg_may_read":
{ Args: { "client": string }; Returns: boolean
                           },
"mfg_order_in":
{ Args: { "order_id": string }; Returns: {
              "client_id": string,
"created_at": string,
"created_by": string | null,
"done_at": string | null,
"done_by": string | null,
"due_on": string | null,
"id": string,
"job_id": string | null,
"number": number,
"product_id": string,
"qty": number,
"started_at": string | null,
"status": string,
"updated_at": string
            }
                          SetofOptions: {
        from: "*"
        to: "mfg_orders"
        isOneToOne: true
        isSetofReturn: false
      } },
"mfg_part_in":
{ Args: { "client": string,"part": string }; Returns: boolean
                           },
"mfg_product_in":
{ Args: { "client": string,"product": string }; Returns: boolean
                           },
"mfg_qty_words":
{ Args: { "n": number }; Returns: string
                           },
"mfg_require_on":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"mfg_require_person":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"mfg_require_planner":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"mfg_short_count":
{ Args: { "order_id": string }; Returns: number
                           },
"mfg_start_order":
{ Args: { "order_id": string }; Returns: (string)[]
                           },
"money_add_line":
{ Args: { "description": string,"invoice_id": string,"kind": string,"part_number": string,"qty": number,"unit_price_cents": number }; Returns: string
                           },
"money_approve":
{ Args: { "invoice_id": string }; Returns: number
                           },
"money_approve_change_order":
{ Args: { "change_order_id": string }; Returns: undefined
                           },
"money_approve_quote":
{ Args: { "quote_id": string }; Returns: undefined
                           },
"money_caller_is_office":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"money_caller_is_person":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"money_change_line":
{ Args: { "description": string,"kind": string,"line_id": string,"part_number": string,"qty": number,"unit_price_cents": number }; Returns: undefined
                           },
"money_change_order_label":
{ Args: { "number": number }; Returns: string
                           },
"money_check_answer":
{ Args: { "answered_on": string,"by_name": string,"client": string,"how": string }; Returns: undefined
                           },
"money_check_line_change":
{ Args: { "inv": Omit<Database["public"]['Tables']["money_invoices"]['Row'], Database["public"]['Tables']["money_invoices"]['ComputedFields']>,"line_kind": string }; Returns: undefined
                           },
"money_check_outside_work_order":
{ Args: { "client": string,"work_order_id": string }; Returns: undefined
                           },
"money_check_quote_parent":
{ Args: { "app": boolean,"change_order_id": string,"client": string,"quote_id": string }; Returns: undefined
                           },
"money_copy_quote":
{ Args: { "quote_id": string }; Returns: string
                           },
"money_dollar_words":
{ Args: { "cents": number }; Returns: string
                           },
"money_dollars":
{ Args: { "cents": number }; Returns: string
                           },
"money_draft_deposit":
{ Args: { "amount_cents": number,"job_id": string,"note": string,"percent": number }; Returns: string
                           },
"money_draft_for_change":
{ Args: { "invoice_id": string }; Returns: {
              "approved_at": string | null,
"approved_by": string | null,
"client_id": string,
"created_at": string,
"created_by": string | null,
"currency": string,
"customer_id": string,
"due_on": string | null,
"id": string,
"issued_on": string | null,
"job_id": string | null,
"kind": string,
"note": string | null,
"number": number | null,
"percent": number | null,
"sequence": number | null,
"status": string,
"subtotal_cents": number,
"tax_cents": number,
"tax_name": string,
"tax_rate_percent": number,
"total_cents": number,
"updated_at": string,
"void_reason": string | null,
"voided_at": string | null,
"voided_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "money_invoices"
        isOneToOne: true
        isSetofReturn: false
      } },
"money_draft_from_job":
{ Args: { "job_id": string }; Returns: string
                           },
"money_draft_progress":
{ Args: { "amount_cents": number,"job_id": string,"note": string,"percent": number }; Returns: string
                           },
"money_draft_step":
{ Args: { "amount_cents": number,"job_id": string,"kind": string,"note": string,"percent": number }; Returns: string
                           },
"money_good_until_warning":
{ Args: { "client": string,"good_until": string,"label": string,"status": string }; Returns: string
                           },
"money_highest_number":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"money_job_billing_rows":
{ Args: Record<PropertyKey, never>; Returns: {
              "agreed_cents": number,"billed_cents": number,"can_add_steps": boolean,"currency": string,"deposit_invoice_id": string,"deposit_number": number,"deposit_status": string,"estimate_cents": number,"final_invoice_id": string,"final_made": boolean,"final_number": number,"final_status": string,"job_id": string,"job_status": string,"left_cents": number,"open_draft": string,"progress_count": number,"quote_id": string,"quote_label": string,"set_price": boolean,"style": string,"warning": string,"words": string
            }[]
                           },
"money_job_for_change_order":
{ Args: { "client": string,"job_id": string }; Returns: {
              "number": number,"status": string
            }[]
                           },
"money_labour_words":
{ Args: { "hours": number }; Returns: string
                           },
"money_line_amount":
{ Args: { "qty": number,"unit_price_cents": number }; Returns: number
                           },
"money_locked_words":
{ Args: { "is_change_order": boolean }; Returns: string
                           },
"money_make_job":
{ Args: { "quote_id": string }; Returns: string
                           },
"money_office_client":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"money_planned_json":
{ Args: { "change_order_id": string,"quote_id": string }; Returns: Json
                           },
"money_quote_agreed":
{ Args: { "q": Omit<Database["public"]['Tables']["money_quotes"]['Row'], Database["public"]['Tables']["money_quotes"]['ComputedFields']> }; Returns: number
                           },
"money_quote_client":
{ Args: { "permission": string }; Returns: string
                           },
"money_quote_file_exists":
{ Args: { "path": string }; Returns: boolean
                           },
"money_quote_label":
{ Args: { "number": number }; Returns: string
                           },
"money_quote_lines_total":
{ Args: { "change_order_id": string,"quote_id": string }; Returns: number
                           },
"money_quote_priced":
{ Args: { "has_lines": boolean,"hourly_rate_cents": number,"style": string,"total_cents": number }; Returns: boolean
                           },
"money_quotes_required":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"money_record_change_order_answer":
{ Args: { "accepted": boolean,"answered_on": string,"by_name": string,"change_order_id": string,"how": string }; Returns: undefined
                           },
"money_record_payment":
{ Args: { "amount_cents": number,"invoice_id": string,"method": string,"note": string,"paid_on": string }; Returns: string
                           },
"money_record_quote_answer":
{ Args: { "accepted": boolean,"answered_on": string,"by_name": string,"how": string,"quote_id": string }; Returns: undefined
                           },
"money_remove_line":
{ Args: { "line_id": string }; Returns: undefined
                           },
"money_require_billing":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"money_require_office":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"money_require_person":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"money_require_quotes":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"money_require_settings_office":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"money_save_quote":
{ Args: { "customer_id": string,"equipment_id": string,"estimate_cents": number,"good_until": string,"hourly_rate_cents": number,"job_type_id": string,"notes": string,"price_cents": number,"quote_id": string,"site_id": string,"style": string,"title": string }; Returns: string
                           },
"money_set_outside_billing":
{ Args: { "how": string,"markup_percent": number,"work_order_id": string }; Returns: undefined
                           },
"money_set_outside_cost":
{ Args: { "actual_cost_cents": number,"work_order_id": string }; Returns: undefined
                           },
"money_settings_can_draft":
{ Args: { "registered": boolean,"s": Omit<Database["public"]['Tables']["money_settings"]['Row'], Database["public"]['Tables']["money_settings"]['ComputedFields']> }; Returns: boolean
                           },
"money_settings_can_number":
{ Args: { "s": Omit<Database["public"]['Tables']["money_settings"]['Row'], Database["public"]['Tables']["money_settings"]['ComputedFields']> }; Returns: boolean
                           },
"money_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"money_take_quote_number":
{ Args: { "client": string }; Returns: number
                           },
"money_tax":
{ Args: { "rate_percent": number,"subtotal_cents": number }; Returns: number
                           },
"money_tax_registered":
{ Args: { "client": string }; Returns: boolean
                           },
"money_void":
{ Args: { "invoice_id": string,"reason": string }; Returns: undefined
                           },
"people_caller_can_edit":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"people_caller_is_solo_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"people_cert_held":
{ Args: { "except_id": string,"kind_id": string,"user_id": string }; Returns: boolean
                           },
"people_cert_person_name":
{ Args: { "client_id": string,"user_id": string }; Returns: string
                           },
"people_check_app_writer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"people_check_cert_writer":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"people_missing_certifications":
{ Args: { "kind_ids": (string)[],"on_day": string,"user_id": string }; Returns: {
              "expires_on": string,"kind_id": string,"kind_name": string,"problem": string
            }[]
                           },
"people_person_is_active":
{ Args: { "user_id": string }; Returns: boolean
                           },
"people_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"scheduling_add_crew":
{ Args: { "user_id": string,"work_order_id": string }; Returns: (string)[]
                           },
"scheduling_and_list":
{ Args: { "items": (string)[] }; Returns: string
                           },
"scheduling_assign":
{ Args: { "expected_minutes"?: number,"job_id": string,"start_time"?: string,"user_id": string,"work_on": string }; Returns: string
                           },
"scheduling_caller_can_cancel":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"scheduling_caller_can_change":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"scheduling_cancel_job":
{ Args: { "job_id": string,"reason": string }; Returns: undefined
                           },
"scheduling_cert_problems":
{ Args: { "kind_ids": (string)[],"on_day": string,"user_id": string }; Returns: {
              "expires_on": string,"kind_id": string,"kind_name": string,"message": string,"problem": string,"valid_from": string
            }[]
                           },
"scheduling_cert_sentence":
{ Args: { "kind_ids": (string)[],"on_day": string,"person_name": string,"user_id": string }; Returns: string
                           },
"scheduling_check_assignment":
{ Args: { "job_id": string,"on_day": string }; Returns: {
              "expires_on": string,"kind_id": string,"kind_name": string,"message": string,"person_name": string,"problem": string,"user_id": string,"valid_from": string
            }[]
                           },
"scheduling_date_words":
{ Args: { "d": string }; Returns: string
                           },
"scheduling_out_sentence":
{ Args: { "job_id": string }; Returns: string
                           },
"scheduling_people_for_job":
{ Args: { "job_id": string,"on_day": string }; Returns: {
              "can_do": boolean,"person_name": string,"reason": string,"role": string,"user_id": string
            }[]
                           },
"scheduling_person_for_work_order":
{ Args: { "user_id": string }; Returns: {
              "client_id": string,
"created_at": string,
"email": string,
"full_name": string,
"id": string,
"role": string,
"status": string
            }
                          SetofOptions: {
        from: "*"
        to: "users"
        isOneToOne: true
        isSetofReturn: false
      } },
"scheduling_recall":
{ Args: { "job_id": string,"reason": string }; Returns: undefined
                           },
"scheduling_recall_work_order":
{ Args: { "reason": string,"work_order_id": string }; Returns: undefined
                           },
"scheduling_remove_person":
{ Args: { "user_id": string,"work_order_id": string }; Returns: (string)[]
                           },
"scheduling_set_supervisor":
{ Args: { "user_id": string,"work_order_id": string }; Returns: (string)[]
                           },
"scheduling_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           },
"scheduling_unassign":
{ Args: { "job_id": string }; Returns: undefined
                           },
"scheduling_who_can_do":
{ Args: { "job_id": string,"on_day": string }; Returns: {
              "person_name": string,"role": string,"user_id": string
            }[]
                           },
"scheduling_work_order_cert_warnings":
{ Args: { "on_day": string,"show_all": boolean,"work_order_id": string }; Returns: (string)[]
                           },
"scheduling_work_order_for_change":
{ Args: { "work_order_id": string }; Returns: {
              "change_order_id": string | null,
"client_id": string,
"created_at": string,
"created_by": string | null,
"done_warnings": (string)[],
"expected_minutes": number | null,
"id": string,
"job_id": string,
"kind": string,
"notes": string | null,
"number": number,
"start_time": string | null,
"status": string,
"title": string,
"updated_at": string,
"vendor_id": string | null,
"vendor_quote_good_until": string | null,
"work_on": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "work_orders"
        isOneToOne: true
        isSetofReturn: false
      } },
"scheduling_work_order_overlaps":
{ Args: { "work_order_id": string }; Returns: (string)[]
                           },
"scheduling_work_order_warnings":
{ Args: { "work_order_id": string }; Returns: (string)[]
                           },
"stations_add_station":
{ Args: { "kind": string,"name": string,"place": string }; Returns: string
                           },
"stations_archive_badge":
{ Args: { "badge_id": string }; Returns: undefined
                           },
"stations_archive_station":
{ Args: { "station_id": string }; Returns: undefined
                           },
"stations_check_manager":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"stations_key_hash":
{ Args: { "device_key": string }; Returns: string
                           },
"stations_make_key":
{ Args: { "label": string,"station_id": string }; Returns: {
              "device_key": string,"key_id": string
            }[]
                           },
"stations_revoke_key":
{ Args: { "key_id": string }; Returns: undefined
                           },
"stations_scan":
{ Args: { "action": string,"badge": string,"key": string,"scanned_at": string,"work_order": string }; Returns: Json
                           },
"stations_set_badge":
{ Args: { "code": string,"person_id": string }; Returns: string
                           },
"stations_setup_status":
{ Args: Record<PropertyKey, never>; Returns: {
              "done": boolean,"missing": (string)[]
            }[]
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            
          }
        }
} as const
