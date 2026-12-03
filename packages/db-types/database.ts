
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
            "audit_log": {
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
                },"clients": {
                  Row: {
                    "created_at": string,"currency": string,"id": string,"name": string,"plan_code": string,"status": string,"time_zone": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"currency"?: string,"id"?: string,"name": string,"plan_code": string,"status"?: string,"time_zone"?: string
                  }
                  Update: {
                    "created_at"?: string,"currency"?: string,"id"?: string,"name"?: string,"plan_code"?: string,"status"?: string,"time_zone"?: string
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
      foreignKeyName: "users_role_fkey"
      columns: ["role"]
isOneToOne: false
      referencedRelation: "roles"
      referencedColumns: ["code"]
    }
                  ]
                }
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "backoffice_directory_write":
{ Args: { "action": string,"args"?: Json }; Returns: Json
                           },
"directory_lookup":
{ Args: { "email": string }; Returns: {
              "api_url": string,"public_key": string,"status": string
            }[]
                           },
"foundation_add_invited_user":
{ Args: { "auth_id": string,"client_id": string,"email": string,"full_name": string,"role": string }; Returns: undefined
                           },
"foundation_auth_facts":
{ Args: { "auth_id": string }; Returns: {
              "email": string,"has_signed_in": boolean
            }[]
                           },
"foundation_caller_is_owner":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_check_new_person":
{ Args: { "auth_id": string,"email": string }; Returns: undefined
                           },
"foundation_client_is_owner":
{ Args: { "auth_id": string }; Returns: {
              "client_id": string,"is_owner": boolean
            }[]
                           },
"foundation_create_client_rows":
{ Args: { "client_name": string,"owner_auth_id": string,"owner_email": string,"owner_full_name": string,"plan_code": string,"time_zone": string }; Returns: string
                           },
"foundation_current_client_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_is_our_side":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"foundation_is_time_zone":
{ Args: { "zone": string }; Returns: boolean
                           },
"foundation_my_status":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"foundation_protect_table":
{ Args: { "target": unknown }; Returns: undefined
                           },
"foundation_rows_pointing_at_user":
{ Args: { "auth_id": string }; Returns: number
                           },
"foundation_undo_create_client":
{ Args: { "client_id": string }; Returns: undefined
                           },
"foundation_undo_invited_user":
{ Args: { "auth_id": string }; Returns: undefined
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
