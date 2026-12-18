export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.1"
  }
  public: {
    Tables: {
      mascot_transactions: {
        Row: {
          amount: number
          created_at: string
          id: string
          reason: string
          ref_key: string
          user_id: string
        }
        Insert: {
          amount: number
          created_at?: string
          id?: string
          reason?: string
          ref_key: string
          user_id: string
        }
        Update: {
          amount?: number
          created_at?: string
          id?: string
          reason?: string
          ref_key?: string
          user_id?: string
        }
        Relationships: []
      }
      mascot_inventory: {
        Row: {
          equipped: boolean
          id: string
          item_key: string
          purchased_at: string
          user_id: string
        }
        Insert: {
          equipped?: boolean
          id?: string
          item_key: string
          purchased_at?: string
          user_id: string
        }
        Update: {
          equipped?: boolean
          id?: string
          item_key?: string
          purchased_at?: string
          user_id?: string
        }
        Relationships: []
      }
      ai_conversations: {
        Row: {
          created_at: string
          id: string
          title: string
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          title?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          title?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      ai_messages: {
        Row: {
          content: string
          conversation_id: string
          created_at: string
          id: string
          role: string
        }
        Insert: {
          content?: string
          conversation_id: string
          created_at?: string
          id?: string
          role?: string
        }
        Update: {
          content?: string
          conversation_id?: string
          created_at?: string
          id?: string
          role?: string
        }
        Relationships: [
          {
            foreignKeyName: "ai_messages_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "ai_conversations"
            referencedColumns: ["id"]
          },
        ]
      }
      awards: {
        Row: {
          award_key: string
          award_type: string
          created_at: string
          description: string
          earned_at: string
          icon: string
          id: string
          metadata: Json | null
          tier: string
          title: string
          user_id: string
        }
        Insert: {
          award_key: string
          award_type: string
          created_at?: string
          description?: string
          earned_at?: string
          icon?: string
          id?: string
          metadata?: Json | null
          tier?: string
          title: string
          user_id: string
        }
        Update: {
          award_key?: string
          award_type?: string
          created_at?: string
          description?: string
          earned_at?: string
          icon?: string
          id?: string
          metadata?: Json | null
          tier?: string
          title?: string
          user_id?: string
        }
        Relationships: []
      }
      biometric_samples: {
        Row: {
          confidence: number | null
          created_at: string
          external_id: string | null
          date_time: string
          hr_bpm: number | null
          hrv_rmssd_ms: number | null
          hrv_sdnn_ms: number | null
          id: string
          illness_flag: boolean
          notes: string | null
          resp_rate_rpm: number | null
          soreness_1_10: number | null
          source: string
          spo2_pct: number | null
          user_id: string
          vo2max_mlkgmin: number | null
        }
        Insert: {
          confidence?: number | null
          created_at?: string
          external_id?: string | null
          date_time?: string
          hr_bpm?: number | null
          hrv_rmssd_ms?: number | null
          hrv_sdnn_ms?: number | null
          id?: string
          illness_flag?: boolean
          notes?: string | null
          resp_rate_rpm?: number | null
          soreness_1_10?: number | null
          source?: string
          spo2_pct?: number | null
          user_id: string
          vo2max_mlkgmin?: number | null
        }
        Update: {
          confidence?: number | null
          created_at?: string
          external_id?: string | null
          date_time?: string
          hr_bpm?: number | null
          hrv_rmssd_ms?: number | null
          hrv_sdnn_ms?: number | null
          id?: string
          illness_flag?: boolean
          notes?: string | null
          resp_rate_rpm?: number | null
          soreness_1_10?: number | null
          source?: string
          spo2_pct?: number | null
          user_id?: string
          vo2max_mlkgmin?: number | null
        }
        Relationships: []
      }
      streak_freezes: {
        Row: {
          id: string
          user_id: string
          acquired_at: string
          used_on: string | null
        }
        Insert: {
          id?: string
          user_id: string
          acquired_at?: string
          used_on?: string | null
        }
        Update: {
          id?: string
          user_id?: string
          acquired_at?: string
          used_on?: string | null
        }
        Relationships: []
      }
      /* Cộng đồng — viết tay khớp `20260927120000_community_foundation.sql`. */
      app_roles: {
        Row: {
          granted_at: string
          granted_by: string | null
          role: string
          user_id: string
        }
        Insert: {
          granted_at?: string
          granted_by?: string | null
          role: string
          user_id: string
        }
        Update: {
          granted_at?: string
          granted_by?: string | null
          role?: string
          user_id?: string
        }
        Relationships: []
      }
      moderation_audit_log: {
        Row: {
          action: string
          actor_id: string | null
          actor_role: string
          created_at: string
          id: number
          metadata: Json
          reason: string
          target_id: string
          target_type: string
        }
        Insert: {
          action: string
          actor_id?: string | null
          actor_role: string
          created_at?: string
          id?: never
          metadata?: Json
          reason?: string
          target_id: string
          target_type: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          actor_role?: string
          created_at?: string
          id?: never
          metadata?: Json
          reason?: string
          target_id?: string
          target_type?: string
        }
        Relationships: []
      }
      community_blocks: {
        Row: {
          blocked_id: string
          blocker_id: string
          created_at: string
        }
        Insert: {
          blocked_id: string
          blocker_id?: string
          created_at?: string
        }
        Update: {
          blocked_id?: string
          blocker_id?: string
          created_at?: string
        }
        Relationships: []
      }
      community_challenges: {
        Row: {
          created_at: string
          description: string
          description_en: string | null
          ends_on: string
          id: string
          kind: string
          reward_coins: number
          starts_on: string
          target: number
          title: string
          title_en: string | null
        }
        Insert: {
          created_at?: string
          description?: string
          description_en?: string | null
          ends_on: string
          id?: string
          kind?: string
          reward_coins?: number
          starts_on: string
          target: number
          title: string
          title_en?: string | null
        }
        Update: {
          created_at?: string
          description?: string
          description_en?: string | null
          ends_on?: string
          id?: string
          kind?: string
          reward_coins?: number
          starts_on?: string
          target?: number
          title?: string
          title_en?: string | null
        }
        Relationships: []
      }
      community_challenge_members: {
        Row: {
          challenge_id: string
          claimed_at: string | null
          joined_at: string
          offset_min: number
          user_id: string
        }
        Insert: {
          challenge_id: string
          claimed_at?: string | null
          joined_at?: string
          offset_min?: number
          user_id?: string
        }
        Update: {
          challenge_id?: string
          claimed_at?: string | null
          joined_at?: string
          offset_min?: number
          user_id?: string
        }
        Relationships: []
      }
      community_comment_mentions: {
        Row: {
          comment_id: string
          user_id: string
        }
        Insert: {
          comment_id: string
          user_id: string
        }
        Update: {
          comment_id?: string
          user_id?: string
        }
        Relationships: []
      }
      community_comments: {
        Row: {
          author_id: string
          body: string
          created_at: string
          hidden: boolean
          id: string
          parent_id: string | null
          post_id: string
          removed_at: string | null
          removed_by: string | null
        }
        Insert: {
          author_id?: string
          body: string
          created_at?: string
          hidden?: boolean
          id?: string
          parent_id?: string | null
          post_id: string
          removed_at?: string | null
          removed_by?: string | null
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          hidden?: boolean
          id?: string
          parent_id?: string | null
          post_id?: string
          removed_at?: string | null
          removed_by?: string | null
        }
        Relationships: []
      }
      community_follows: {
        Row: {
          created_at: string
          followee_id: string
          follower_id: string
        }
        Insert: {
          created_at?: string
          followee_id: string
          follower_id?: string
        }
        Update: {
          created_at?: string
          followee_id?: string
          follower_id?: string
        }
        Relationships: []
      }
      community_likes: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          post_id: string
          user_id?: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: []
      }
      community_mutes: {
        Row: {
          created_at: string
          muted_id: string
          until: string
          user_id: string
        }
        Insert: {
          created_at?: string
          muted_id: string
          until?: string
          user_id?: string
        }
        Update: {
          created_at?: string
          muted_id?: string
          until?: string
          user_id?: string
        }
        Relationships: []
      }
      community_notifications: {
        Row: {
          actor_id: string | null
          challenge_id: string | null
          comment_id: string | null
          created_at: string
          id: string
          kind: string
          milestone: number | null
          payload: Json
          post_id: string | null
          read_at: string | null
          user_id: string
        }
        Insert: {
          actor_id: string | null
          challenge_id?: string | null
          comment_id?: string | null
          created_at?: string
          id?: string
          kind: string
          milestone?: number | null
          payload?: Json
          post_id?: string | null
          read_at?: string | null
          user_id: string
        }
        Update: {
          actor_id?: string | null
          challenge_id?: string | null
          comment_id?: string | null
          created_at?: string
          id?: string
          kind?: string
          milestone?: number | null
          payload?: Json
          post_id?: string | null
          read_at?: string | null
          user_id?: string
        }
        Relationships: []
      }
      /* Thư viện ảnh của app (#163): người dùng chỉ ĐỌC; chỉ service_role ghi. */
      community_art: {
        Row: {
          active: boolean
          alt_en: string
          alt_vi: string
          created_at: string
          id: string
          kind: string
          path: string
          sort: number
          style: string
          tags: string[]
        }
        Insert: {
          active?: boolean
          alt_en: string
          alt_vi: string
          created_at?: string
          id?: string
          kind: string
          path: string
          sort?: number
          style: string
          tags?: string[]
        }
        Update: {
          active?: boolean
          alt_en?: string
          alt_vi?: string
          created_at?: string
          id?: string
          kind?: string
          path?: string
          sort?: number
          style?: string
          tags?: string[]
        }
        Relationships: []
      }
      /* Ai đã thử buổi tập nào (20261007120000): mỗi người một lần mỗi bài. */
      community_post_hides: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          post_id: string
          user_id?: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: []
      }
      community_post_tries: {
        Row: {
          post_id: string
          tried_at: string
          user_id: string
        }
        Insert: {
          post_id: string
          tried_at?: string
          user_id?: string
        }
        Update: {
          post_id?: string
          tried_at?: string
          user_id?: string
        }
        Relationships: []
      }
      community_posts: {
        Row: {
          art_id: string | null
          author_id: string
          caption: string
          comment_count: number
          comments_off: boolean
          created_at: string
          hidden: boolean
          id: string
          image_source: string
          kind: string
          like_count: number
          payload: Json
          removed_at: string | null
          removed_by: string | null
          save_count: number
          source_id: string | null
          try_count: number
          useful_score: number
          visibility: string
        }
        Insert: {
          art_id?: string | null
          author_id: string
          caption?: string
          comment_count?: number
          comments_off?: boolean
          created_at?: string
          hidden?: boolean
          id?: string
          image_source?: string
          kind: string
          like_count?: number
          payload: Json
          removed_at?: string | null
          removed_by?: string | null
          save_count?: number
          source_id?: string | null
          try_count?: number
          useful_score?: number
          visibility?: string
        }
        Update: {
          art_id?: string | null
          author_id?: string
          caption?: string
          comment_count?: number
          comments_off?: boolean
          created_at?: string
          hidden?: boolean
          id?: string
          image_source?: string
          kind?: string
          like_count?: number
          payload?: Json
          removed_at?: string | null
          removed_by?: string | null
          save_count?: number
          source_id?: string | null
          try_count?: number
          useful_score?: number
          visibility?: string
        }
        Relationships: []
      }
      community_profiles: {
        Row: {
          bio: string
          created_at: string
          display_name: string
          display_name_folded: string | null
          handle: string
          is_official: boolean
          mascot_id: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          bio?: string
          created_at?: string
          display_name: string
          display_name_folded?: never
          handle: string
          is_official?: boolean
          mascot_id?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          bio?: string
          created_at?: string
          display_name?: string
          display_name_folded?: never
          handle?: string
          is_official?: boolean
          mascot_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      community_reports: {
        Row: {
          comment_id: string | null
          counted: boolean
          created_at: string
          id: string
          note: string
          post_id: string | null
          reason: string
          reported_user_id: string | null
          reporter_id: string
          status: string
        }
        Insert: {
          comment_id?: string | null
          counted?: boolean
          created_at?: string
          id?: string
          note?: string
          post_id?: string | null
          reason: string
          reported_user_id?: string | null
          reporter_id?: string
          status?: string
        }
        Update: {
          comment_id?: string | null
          counted?: boolean
          created_at?: string
          id?: string
          note?: string
          post_id?: string | null
          reason?: string
          reported_user_id?: string | null
          reporter_id?: string
          status?: string
        }
        Relationships: []
      }
      community_restrictions: {
        Row: {
          created_at: string
          created_by: string
          reason: string
          until: string
          user_id: string
        }
        Insert: {
          created_at?: string
          created_by: string
          reason?: string
          until: string
          user_id: string
        }
        Update: {
          created_at?: string
          created_by?: string
          reason?: string
          until?: string
          user_id?: string
        }
        Relationships: []
      }
      community_review_requests: {
        Row: {
          comment_id: string | null
          created_at: string
          decided_at: string | null
          decided_by: string | null
          id: string
          message: string
          post_id: string | null
          requester_id: string
          status: string
        }
        Insert: {
          comment_id?: string | null
          created_at?: string
          decided_at?: string | null
          decided_by?: string | null
          id?: string
          message?: string
          post_id?: string | null
          requester_id: string
          status?: string
        }
        Update: {
          comment_id?: string | null
          created_at?: string
          decided_at?: string | null
          decided_by?: string | null
          id?: string
          message?: string
          post_id?: string | null
          requester_id?: string
          status?: string
        }
        Relationships: []
      }
      community_saves: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        Insert: {
          created_at?: string
          post_id: string
          user_id?: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: []
      }
      community_settings: {
        Row: {
          default_visibility: string
          discover_kinds: string[]
          dm_from: string
          notify_challenges: boolean
          notify_comments: boolean
          notify_follows: boolean
          notify_likes: boolean
          notify_mentions: boolean
          notify_saves: boolean
          notify_tries: boolean
          show_badges: boolean
          updated_at: string
          user_id: string
        }
        Insert: {
          default_visibility?: string
          discover_kinds?: string[]
          dm_from?: string
          notify_challenges?: boolean
          notify_comments?: boolean
          notify_follows?: boolean
          notify_likes?: boolean
          notify_mentions?: boolean
          notify_saves?: boolean
          notify_tries?: boolean
          show_badges?: boolean
          updated_at?: string
          user_id?: string
        }
        Update: {
          default_visibility?: string
          discover_kinds?: string[]
          dm_from?: string
          notify_challenges?: boolean
          notify_comments?: boolean
          notify_follows?: boolean
          notify_likes?: boolean
          notify_mentions?: boolean
          notify_saves?: boolean
          notify_tries?: boolean
          show_badges?: boolean
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      coach_memory: {
        Row: {
          id: string
          user_id: string
          kind: string
          fact: string
          first_seen: string
          last_confirmed: string
          source_excerpt: string | null
        }
        Insert: {
          id?: string
          user_id: string
          kind: string
          fact: string
          first_seen?: string
          last_confirmed?: string
          source_excerpt?: string | null
        }
        Update: {
          id?: string
          user_id?: string
          kind?: string
          fact?: string
          first_seen?: string
          last_confirmed?: string
          source_excerpt?: string | null
        }
        Relationships: []
      }
      body_measurements: {
        Row: {
          bicep_left_cm: number | null
          bicep_right_cm: number | null
          body_fat_pct: number | null
          calf_left_cm: number | null
          calf_right_cm: number | null
          chest_cm: number | null
          created_at: string
          date: string
          hips_cm: number | null
          id: string
          neck_cm: number | null
          notes: string | null
          shoulders_cm: number | null
          thigh_left_cm: number | null
          thigh_right_cm: number | null
          updated_at: string
          user_id: string
          waist_cm: number | null
        }
        Insert: {
          bicep_left_cm?: number | null
          bicep_right_cm?: number | null
          body_fat_pct?: number | null
          calf_left_cm?: number | null
          calf_right_cm?: number | null
          chest_cm?: number | null
          created_at?: string
          date: string
          hips_cm?: number | null
          id?: string
          neck_cm?: number | null
          notes?: string | null
          shoulders_cm?: number | null
          thigh_left_cm?: number | null
          thigh_right_cm?: number | null
          updated_at?: string
          user_id: string
          waist_cm?: number | null
        }
        Update: {
          bicep_left_cm?: number | null
          bicep_right_cm?: number | null
          body_fat_pct?: number | null
          calf_left_cm?: number | null
          calf_right_cm?: number | null
          chest_cm?: number | null
          created_at?: string
          date?: string
          hips_cm?: number | null
          id?: string
          neck_cm?: number | null
          notes?: string | null
          shoulders_cm?: number | null
          thigh_left_cm?: number | null
          thigh_right_cm?: number | null
          updated_at?: string
          user_id?: string
          waist_cm?: number | null
        }
        Relationships: []
      }
      daily_logs: {
        Row: {
          active_kcal: number | null
          active_minutes: number | null
          acwr: number | null
          carbs_g: number | null
          created_at: string
          date: string
          fat_g: number | null
          fiber_g: number | null
          id: string
          kcal: number | null
          protein_g: number | null
          readiness_explain: string | null
          readiness_recommendation: string | null
          readiness_score: number | null
          readiness_status: string | null
          sleep_duration_min: number | null
          sleep_quality: number | null
          steps: number | null
          supplement_planned: number | null
          supplement_taken: number | null
          updated_at: string
          user_id: string
          volume_load: number | null
          water_ml: number | null
          workout_count: number | null
        }
        Insert: {
          active_kcal?: number | null
          active_minutes?: number | null
          acwr?: number | null
          carbs_g?: number | null
          created_at?: string
          date: string
          fat_g?: number | null
          fiber_g?: number | null
          id?: string
          kcal?: number | null
          protein_g?: number | null
          readiness_explain?: string | null
          readiness_recommendation?: string | null
          readiness_score?: number | null
          readiness_status?: string | null
          sleep_duration_min?: number | null
          sleep_quality?: number | null
          steps?: number | null
          supplement_planned?: number | null
          supplement_taken?: number | null
          updated_at?: string
          user_id: string
          volume_load?: number | null
          water_ml?: number | null
          workout_count?: number | null
        }
        Update: {
          active_kcal?: number | null
          active_minutes?: number | null
          acwr?: number | null
          carbs_g?: number | null
          created_at?: string
          date?: string
          fat_g?: number | null
          fiber_g?: number | null
          id?: string
          kcal?: number | null
          protein_g?: number | null
          readiness_explain?: string | null
          readiness_recommendation?: string | null
          readiness_score?: number | null
          readiness_status?: string | null
          sleep_duration_min?: number | null
          sleep_quality?: number | null
          steps?: number | null
          supplement_planned?: number | null
          supplement_taken?: number | null
          updated_at?: string
          user_id?: string
          volume_load?: number | null
          water_ml?: number | null
          workout_count?: number | null
        }
        Relationships: []
      }
      entitlements: {
        Row: {
          user_id: string
          tier: string
          store: string | null
          store_txn_id: string | null
          expires_at: string | null
          updated_at: string
          historical_tier: string | null
          historical_store_txn_id: string | null
          historical_expires_at: string | null
        }
        Insert: {
          user_id: string
          tier?: string
          store?: string | null
          store_txn_id?: string | null
          expires_at?: string | null
          updated_at?: string
          historical_tier?: string | null
          historical_store_txn_id?: string | null
          historical_expires_at?: string | null
        }
        Update: {
          user_id?: string
          tier?: string
          store?: string | null
          store_txn_id?: string | null
          expires_at?: string | null
          updated_at?: string
          historical_tier?: string | null
          historical_store_txn_id?: string | null
          historical_expires_at?: string | null
        }
        Relationships: []
      }
      exercise_guide_content: {
        Row: {
          common_mistakes: string[]
          created_at: string
          exercise_id: string
          form_cues: string[]
          id: string
          instructions: string[]
          locale: string
          updated_at: string
        }
        Insert: {
          common_mistakes?: string[]
          created_at?: string
          exercise_id: string
          form_cues?: string[]
          id?: string
          instructions?: string[]
          locale: string
          updated_at?: string
        }
        Update: {
          common_mistakes?: string[]
          created_at?: string
          exercise_id?: string
          form_cues?: string[]
          id?: string
          instructions?: string[]
          locale?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "exercise_guide_content_exercise_id_fkey"
            columns: ["exercise_id"]
            isOneToOne: false
            referencedRelation: "exercises"
            referencedColumns: ["id"]
          },
        ]
      }
      exercise_media: {
        Row: {
          alt: string | null
          created_at: string
          duration_s: number | null
          exercise_id: string
          id: string
          kind: string
          poster_uri: string | null
          position: number
          updated_at: string
          uri: string
        }
        Insert: {
          alt?: string | null
          created_at?: string
          duration_s?: number | null
          exercise_id: string
          id?: string
          kind: string
          poster_uri?: string | null
          position?: number
          updated_at?: string
          uri: string
        }
        Update: {
          alt?: string | null
          created_at?: string
          duration_s?: number | null
          exercise_id?: string
          id?: string
          kind?: string
          poster_uri?: string | null
          position?: number
          updated_at?: string
          uri?: string
        }
        Relationships: [
          {
            foreignKeyName: "exercise_media_exercise_id_fkey"
            columns: ["exercise_id"]
            isOneToOne: false
            referencedRelation: "exercises"
            referencedColumns: ["id"]
          },
        ]
      }
      exercise_media_content: {
        Row: {
          created_at: string
          description: string
          id: string
          locale: string
          media_id: string
          title: string
          updated_at: string
        }
        Insert: {
          created_at?: string
          description?: string
          id?: string
          locale: string
          media_id: string
          title: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string
          id?: string
          locale?: string
          media_id?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "exercise_media_content_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "exercise_media"
            referencedColumns: ["id"]
          },
        ]
      }
      exercises: {
        Row: {
          common_mistakes: string[] | null
          created_at: string
          equipment: string | null
          exercise_kind: string | null
          form_cues: string[] | null
          id: string
          image_paths: string[] | null
          instructions_en: string[] | null
          muscle_group: string
          name: string
          name_en: string | null
          name_es: string | null
          name_vi: string | null
          search_text: string | null
          source: string | null
          source_ref: string | null
          updated_at: string
          user_id: string | null
          video_url: string | null
        }
        Insert: {
          common_mistakes?: string[] | null
          created_at?: string
          equipment?: string | null
          exercise_kind?: string | null
          form_cues?: string[] | null
          id?: string
          image_paths?: string[] | null
          instructions_en?: string[] | null
          muscle_group?: string
          name: string
          name_en?: string | null
          name_es?: string | null
          name_vi?: string | null
          search_text?: string | null
          source?: string | null
          source_ref?: string | null
          updated_at?: string
          user_id?: string | null
          video_url?: string | null
        }
        Update: {
          common_mistakes?: string[] | null
          created_at?: string
          equipment?: string | null
          exercise_kind?: string | null
          form_cues?: string[] | null
          id?: string
          image_paths?: string[] | null
          instructions_en?: string[] | null
          muscle_group?: string
          name?: string
          name_en?: string | null
          name_es?: string | null
          name_vi?: string | null
          search_text?: string | null
          source?: string | null
          source_ref?: string | null
          updated_at?: string
          user_id?: string | null
          video_url?: string | null
        }
        Relationships: []
      }
      food_items: {
        Row: {
          brand: string | null
          carbs_g: number
          created_at: string
          fat_g: number
          fiber_g: number
          id: string
          is_estimate: boolean
          is_favorite: boolean | null
          kcal: number
          name: string
          name_en: string | null
          name_es: string | null
          name_vi: string | null
          portion_en: string | null
          portion_es: string | null
          portion_vi: string | null
          price_per_serving: number | null
          protein_g: number
          search_text: string | null
          serving_g: number
          source: string | null
          source_ref: string | null
          tags: string[] | null
          updated_at: string
          user_id: string | null
        }
        Insert: {
          brand?: string | null
          carbs_g?: number
          created_at?: string
          fat_g?: number
          fiber_g?: number
          id?: string
          is_estimate?: boolean
          is_favorite?: boolean | null
          kcal?: number
          name: string
          name_en?: string | null
          name_es?: string | null
          name_vi?: string | null
          portion_en?: string | null
          portion_es?: string | null
          portion_vi?: string | null
          price_per_serving?: number | null
          protein_g?: number
          search_text?: string | null
          serving_g?: number
          source?: string | null
          source_ref?: string | null
          tags?: string[] | null
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          brand?: string | null
          carbs_g?: number
          created_at?: string
          fat_g?: number
          fiber_g?: number
          id?: string
          is_estimate?: boolean
          is_favorite?: boolean | null
          kcal?: number
          name?: string
          name_en?: string | null
          name_es?: string | null
          name_vi?: string | null
          portion_en?: string | null
          portion_es?: string | null
          portion_vi?: string | null
          price_per_serving?: number | null
          protein_g?: number
          search_text?: string | null
          serving_g?: number
          source?: string | null
          source_ref?: string | null
          tags?: string[] | null
          updated_at?: string
          user_id?: string | null
        }
        Relationships: []
      }
      grocery_items: {
        Row: {
          category: string | null
          checked: boolean | null
          created_at: string
          id: string
          name: string
          price: number | null
          quantity: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          category?: string | null
          checked?: boolean | null
          created_at?: string
          id?: string
          name: string
          price?: number | null
          quantity?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          category?: string | null
          checked?: boolean | null
          created_at?: string
          id?: string
          name?: string
          price?: number | null
          quantity?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      habit_nudges: {
        Row: {
          created_at: string
          enabled: boolean | null
          frequency_cap: number | null
          id: string
          message: string
          priority: string | null
          type: string
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          enabled?: boolean | null
          frequency_cap?: number | null
          id?: string
          message?: string
          priority?: string | null
          type: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          enabled?: boolean | null
          frequency_cap?: number | null
          id?: string
          message?: string
          priority?: string | null
          type?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      meal_entries: {
        Row: {
          created_at: string
          date_time: string
          id: string
          meal_type: string
          total_carbs_g: number
          total_fat_g: number
          total_fiber_g: number
          total_kcal: number
          total_protein_g: number
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          date_time?: string
          id?: string
          meal_type?: string
          total_carbs_g?: number
          total_fat_g?: number
          total_fiber_g?: number
          total_kcal?: number
          total_protein_g?: number
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          date_time?: string
          id?: string
          meal_type?: string
          total_carbs_g?: number
          total_fat_g?: number
          total_fiber_g?: number
          total_kcal?: number
          total_protein_g?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      meal_entry_items: {
        Row: {
          carbs_g: number
          created_at: string
          fat_g: number
          fiber_g: number
          food_item_id: string | null
          food_name: string
          id: string
          kcal: number
          meal_entry_id: string
          protein_g: number
          servings: number
        }
        Insert: {
          carbs_g?: number
          created_at?: string
          fat_g?: number
          fiber_g?: number
          food_item_id?: string | null
          food_name?: string
          id?: string
          kcal?: number
          meal_entry_id: string
          protein_g?: number
          servings?: number
        }
        Update: {
          carbs_g?: number
          created_at?: string
          fat_g?: number
          fiber_g?: number
          food_item_id?: string | null
          food_name?: string
          id?: string
          kcal?: number
          meal_entry_id?: string
          protein_g?: number
          servings?: number
        }
        Relationships: [
          {
            foreignKeyName: "meal_entry_items_food_item_id_fkey"
            columns: ["food_item_id"]
            isOneToOne: false
            referencedRelation: "food_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meal_entry_items_meal_entry_id_fkey"
            columns: ["meal_entry_id"]
            isOneToOne: false
            referencedRelation: "meal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      meal_plan_items: {
        Row: {
          carbs_g: number | null
          created_at: string
          day_index: number
          fat_g: number | null
          fiber_g: number | null
          food_item_id: string | null
          food_name: string
          id: string
          kcal: number | null
          meal_plan_id: string
          meal_type: string
          protein_g: number | null
          serving_g: number | null
        }
        Insert: {
          carbs_g?: number | null
          created_at?: string
          day_index?: number
          fat_g?: number | null
          fiber_g?: number | null
          food_item_id?: string | null
          food_name?: string
          id?: string
          kcal?: number | null
          meal_plan_id: string
          meal_type?: string
          protein_g?: number | null
          serving_g?: number | null
        }
        Update: {
          carbs_g?: number | null
          created_at?: string
          day_index?: number
          fat_g?: number | null
          fiber_g?: number | null
          food_item_id?: string | null
          food_name?: string
          id?: string
          kcal?: number | null
          meal_plan_id?: string
          meal_type?: string
          protein_g?: number | null
          serving_g?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "meal_plan_items_food_item_id_fkey"
            columns: ["food_item_id"]
            isOneToOne: false
            referencedRelation: "food_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meal_plan_items_meal_plan_id_fkey"
            columns: ["meal_plan_id"]
            isOneToOne: false
            referencedRelation: "meal_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      meal_plans: {
        Row: {
          created_at: string
          end_date: string | null
          goal: string | null
          id: string
          meals_per_day: number | null
          name: string
          start_date: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          end_date?: string | null
          goal?: string | null
          id?: string
          meals_per_day?: number | null
          name?: string
          start_date?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          end_date?: string | null
          goal?: string | null
          id?: string
          meals_per_day?: number | null
          name?: string
          start_date?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      profiles: {
        Row: {
          activity_level: string | null
          allergies: string[] | null
          created_at: string
          dietary_preference: string | null
          disliked_foods: string[] | null
          dob: string | null
          dob_confirmed: boolean
          goal: string | null
          height_cm: number | null
          id: string
          macro_carbs_g: number | null
          macro_fat_g: number | null
          macro_fiber_g: number | null
          macro_protein_g: number | null
          name: string
          onboarding_completed: boolean | null
          sex: string | null
          sleep_target_bedtime: string | null
          sleep_target_bedtime_set: boolean
          sleep_target_hours: number | null
          sleep_target_waketime: string | null
          sleep_target_waketime_set: boolean
          tdee_target_kcal: number | null
          training_level: string | null
          units_height: string | null
          units_weight: string | null
          updated_at: string
          user_id: string
          water_target_ml: number | null
          weight_kg: number | null
          work_type: string | null
        }
        Insert: {
          activity_level?: string | null
          allergies?: string[] | null
          created_at?: string
          dietary_preference?: string | null
          disliked_foods?: string[] | null
          dob?: string | null
          dob_confirmed?: boolean
          goal?: string | null
          height_cm?: number | null
          id?: string
          macro_carbs_g?: number | null
          macro_fat_g?: number | null
          macro_fiber_g?: number | null
          macro_protein_g?: number | null
          name?: string
          onboarding_completed?: boolean | null
          sex?: string | null
          sleep_target_bedtime?: string | null
          sleep_target_bedtime_set?: boolean
          sleep_target_hours?: number | null
          sleep_target_waketime?: string | null
          sleep_target_waketime_set?: boolean
          tdee_target_kcal?: number | null
          training_level?: string | null
          units_height?: string | null
          units_weight?: string | null
          updated_at?: string
          user_id: string
          water_target_ml?: number | null
          weight_kg?: number | null
          work_type?: string | null
        }
        Update: {
          activity_level?: string | null
          allergies?: string[] | null
          created_at?: string
          dietary_preference?: string | null
          disliked_foods?: string[] | null
          dob?: string | null
          dob_confirmed?: boolean
          goal?: string | null
          height_cm?: number | null
          id?: string
          macro_carbs_g?: number | null
          macro_fat_g?: number | null
          macro_fiber_g?: number | null
          macro_protein_g?: number | null
          name?: string
          onboarding_completed?: boolean | null
          sex?: string | null
          sleep_target_bedtime?: string | null
          sleep_target_bedtime_set?: boolean
          sleep_target_hours?: number | null
          sleep_target_waketime?: string | null
          sleep_target_waketime_set?: boolean
          tdee_target_kcal?: number | null
          training_level?: string | null
          units_height?: string | null
          units_weight?: string | null
          updated_at?: string
          user_id?: string
          water_target_ml?: number | null
          weight_kg?: number | null
          work_type?: string | null
        }
        Relationships: []
      }
      progress_photos: {
        Row: {
          created_at: string
          date: string
          id: string
          notes: string | null
          photo_url: string
          pose: string | null
          user_id: string
        }
        Insert: {
          created_at?: string
          date?: string
          id?: string
          notes?: string | null
          photo_url: string
          pose?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          date?: string
          id?: string
          notes?: string | null
          photo_url?: string
          pose?: string | null
          user_id?: string
        }
        Relationships: []
      }
      routine_days: {
        Row: {
          created_at: string
          day_of_week: number
          id: string
          is_deload: boolean | null
          is_rest: boolean | null
          notes: string | null
          start_time: string | null
          template_id: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          day_of_week: number
          id?: string
          is_deload?: boolean | null
          is_rest?: boolean | null
          notes?: string | null
          start_time?: string | null
          template_id?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          day_of_week?: number
          id?: string
          is_deload?: boolean | null
          is_rest?: boolean | null
          notes?: string | null
          start_time?: string | null
          template_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "routine_days_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "workout_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      scan_history: {
        Row: {
          created_at: string
          id: string
          image_preview: string | null
          items: Json
          mode: string
          scanned_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          id?: string
          image_preview?: string | null
          items?: Json
          mode?: string
          scanned_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          image_preview?: string | null
          items?: Json
          mode?: string
          scanned_at?: string
          user_id?: string
        }
        Relationships: []
      }
      sleep_logs: {
        Row: {
          bedtime: string
          caffeine_cutoff_time: string | null
          created_at: string
          deep_min: number | null
          id: string
          source: string
          asleep_min: number | null
          external_id: string | null
          light_min: number | null
          quality: number | null
          rem_min: number | null
          screen_off_time: string | null
          updated_at: string
          user_id: string
          waketime: string
        }
        Insert: {
          bedtime: string
          caffeine_cutoff_time?: string | null
          created_at?: string
          deep_min?: number | null
          id?: string
          source?: string
          asleep_min?: number | null
          external_id?: string | null
          light_min?: number | null
          quality?: number | null
          rem_min?: number | null
          screen_off_time?: string | null
          updated_at?: string
          user_id: string
          waketime: string
        }
        Update: {
          bedtime?: string
          caffeine_cutoff_time?: string | null
          created_at?: string
          deep_min?: number | null
          id?: string
          source?: string
          asleep_min?: number | null
          external_id?: string | null
          light_min?: number | null
          quality?: number | null
          rem_min?: number | null
          screen_off_time?: string | null
          updated_at?: string
          user_id?: string
          waketime?: string
        }
        Relationships: []
      }
      supplement_intake_logs: {
        Row: {
          created_at: string
          date_time: string
          dose_override: string | null
          id: string
          supplement_id: string
          taken: boolean | null
          user_id: string
        }
        Insert: {
          created_at?: string
          date_time?: string
          dose_override?: string | null
          id?: string
          supplement_id: string
          taken?: boolean | null
          user_id: string
        }
        Update: {
          created_at?: string
          date_time?: string
          dose_override?: string | null
          id?: string
          supplement_id?: string
          taken?: boolean | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "supplement_intake_logs_supplement_id_fkey"
            columns: ["supplement_id"]
            isOneToOne: false
            referencedRelation: "supplements"
            referencedColumns: ["id"]
          },
        ]
      }
      supplements: {
        Row: {
          category: string | null
          created_at: string
          cycle_mode: string | null
          cycle_off_weeks: number | null
          cycle_on_weeks: number | null
          cycle_start_date: string | null
          dose_text: string | null
          id: string
          name: string
          notes: string | null
          timing: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          category?: string | null
          created_at?: string
          cycle_mode?: string | null
          cycle_off_weeks?: number | null
          cycle_on_weeks?: number | null
          cycle_start_date?: string | null
          dose_text?: string | null
          id?: string
          name: string
          notes?: string | null
          timing?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          category?: string | null
          created_at?: string
          cycle_mode?: string | null
          cycle_off_weeks?: number | null
          cycle_on_weeks?: number | null
          cycle_start_date?: string | null
          dose_text?: string | null
          id?: string
          name?: string
          notes?: string | null
          timing?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      water_logs: {
        Row: {
          amount_ml: number
          created_at: string
          date: string
          id: string
          logged_at: string
          user_id: string
        }
        Insert: {
          amount_ml?: number
          created_at?: string
          date?: string
          id?: string
          logged_at?: string
          user_id: string
        }
        Update: {
          amount_ml?: number
          created_at?: string
          date?: string
          id?: string
          logged_at?: string
          user_id?: string
        }
        Relationships: []
      }
      wearable_sources: {
        Row: {
          connected: boolean | null
          created_at: string
          id: string
          last_sync: string | null
          provider: string
          updated_at: string
          user_id: string
        }
        Insert: {
          connected?: boolean | null
          created_at?: string
          id?: string
          last_sync?: string | null
          provider: string
          updated_at?: string
          user_id: string
        }
        Update: {
          connected?: boolean | null
          created_at?: string
          id?: string
          last_sync?: string | null
          provider?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      weekly_challenges: {
        Row: {
          challenge_key: string
          completed: boolean
          completed_at: string | null
          created_at: string
          current_value: number
          description: string
          icon: string
          id: string
          reward_tier: string
          reward_title: string | null
          target_value: number
          title: string
          updated_at: string
          user_id: string
          week_start: string
        }
        Insert: {
          challenge_key: string
          completed?: boolean
          completed_at?: string | null
          created_at?: string
          current_value?: number
          description?: string
          icon?: string
          id?: string
          reward_tier?: string
          reward_title?: string | null
          target_value?: number
          title: string
          updated_at?: string
          user_id: string
          week_start: string
        }
        Update: {
          challenge_key?: string
          completed?: boolean
          completed_at?: string | null
          created_at?: string
          current_value?: number
          description?: string
          icon?: string
          id?: string
          reward_tier?: string
          reward_title?: string | null
          target_value?: number
          title?: string
          updated_at?: string
          user_id?: string
          week_start?: string
        }
        Relationships: []
      }
      weekly_reviews: {
        Row: {
          avg_kcal: number | null
          avg_protein_g: number | null
          avg_sleep_min: number | null
          created_at: string
          id: string
          insights: Json | null
          readiness_avg: number | null
          recommendations: Json | null
          updated_at: string
          user_id: string
          week_start_date: string
          workout_completion_pct: number | null
        }
        Insert: {
          avg_kcal?: number | null
          avg_protein_g?: number | null
          avg_sleep_min?: number | null
          created_at?: string
          id?: string
          insights?: Json | null
          readiness_avg?: number | null
          recommendations?: Json | null
          updated_at?: string
          user_id: string
          week_start_date: string
          workout_completion_pct?: number | null
        }
        Update: {
          avg_kcal?: number | null
          avg_protein_g?: number | null
          avg_sleep_min?: number | null
          created_at?: string
          id?: string
          insights?: Json | null
          readiness_avg?: number | null
          recommendations?: Json | null
          updated_at?: string
          user_id?: string
          week_start_date?: string
          workout_completion_pct?: number | null
        }
        Relationships: []
      }
      weight_logs: {
        Row: {
          created_at: string
          date: string
          id: string
          notes: string | null
          user_id: string
          weight_kg: number
        }
        Insert: {
          created_at?: string
          date: string
          id?: string
          notes?: string | null
          user_id: string
          weight_kg: number
        }
        Update: {
          created_at?: string
          date?: string
          id?: string
          notes?: string | null
          user_id?: string
          weight_kg?: number
        }
        Relationships: []
      }
      workout_sessions: {
        Row: {
          created_at: string
          date_time: string
          duration_sec: number | null
          id: string
          source: string
          external_id: string | null
          pain_flags: Json | null
          pr_detected: boolean | null
          session_rpe: number | null
          session_rpe_source: string | null
          sets: Json
          skipped_exercises: Json | null
          started_at: string | null
          template_id: string | null
          template_name: string | null
          updated_at: string
          user_id: string
          volume_load: number
        }
        Insert: {
          created_at?: string
          date_time?: string
          duration_sec?: number | null
          id?: string
          source?: string
          external_id?: string | null
          pain_flags?: Json | null
          pr_detected?: boolean | null
          session_rpe?: number | null
          session_rpe_source?: string | null
          sets?: Json
          skipped_exercises?: Json | null
          started_at?: string | null
          template_id?: string | null
          template_name?: string | null
          updated_at?: string
          user_id: string
          volume_load?: number
        }
        Update: {
          created_at?: string
          date_time?: string
          duration_sec?: number | null
          id?: string
          source?: string
          external_id?: string | null
          pain_flags?: Json | null
          pr_detected?: boolean | null
          session_rpe?: number | null
          session_rpe_source?: string | null
          sets?: Json
          skipped_exercises?: Json | null
          started_at?: string | null
          template_id?: string | null
          template_name?: string | null
          updated_at?: string
          user_id?: string
          volume_load?: number
        }
        Relationships: [
          {
            foreignKeyName: "workout_sessions_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "workout_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      workout_templates: {
        Row: {
          created_at: string
          exercises: Json
          id: string
          name: string
          type: string | null
          updated_at: string
          user_id: string
        }
        Insert: {
          created_at?: string
          exercises?: Json
          id?: string
          name: string
          type?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          exercises?: Json
          id?: string
          name?: string
          type?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      /* Hand-written, like the columns above: these are the RPCs that exist
         because the tables behind them refuse client writes. Regenerating this
         file from the live project will produce them properly. */
      mod_restrict: {
        Args: { p_hours: number; p_reason: string; p_user: string }
        Returns: string
      }
      mod_unrestrict: {
        Args: { p_reason: string; p_user: string }
        Returns: undefined
      }
      mod_user_restriction: {
        Args: { p_user: string }
        Returns: Json
      }
      claim_ai_call: {
        Args: { p_kind: string }
        Returns: boolean
      }
      /* The caller names the event; the server prices it from `reward_prices`.
         `earn_mascot_coins` is the old three-argument form, kept so app builds
         already on somebody's phone keep working — its `p_amount` is now
         accepted and discarded. Nothing new should call it. */
      claim_quest_reward: {
        Args: { p_ref_key: string; p_reason?: string }
        Returns: number
      }
      earn_mascot_coins: {
        Args: { p_ref_key: string; p_amount: number; p_reason?: string }
        Returns: number
      }
      buy_mascot_item: {
        Args: { p_item_key: string }
        Returns: number
      }
      /* `p_request_id` is one intention, stable across its retries — the
         ledger's UNIQUE(user_id, ref_key) is what makes a repeat converge
         instead of charging again. See 20260820120000. The zero-argument form
         still exists for builds already installed and is NOT idempotent. */
      buy_streak_freeze: {
        Args: { p_request_id: string }
        Returns: number
      }
      use_streak_freeze: {
        Args: { p_date: string }
        Returns: boolean
      }
      current_tier: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      /* Nơi DUY NHẤT sinh ra một bài cộng đồng: `community_posts` không có
         policy INSERT. Trả về id bài. */
      share_workout: {
        Args: { p_session_id: string; p_caption?: string; p_visibility?: string; p_minutes?: number }
        Returns: string
      }
      /* Bài Progress (#8). `build_progress_payload` là hàm DUY NHẤT dựng
         payload — màn chia sẻ gọi nó để xem trước, `share_progress` gọi nó để
         đăng. */
      build_progress_payload: {
        Args: { p_weeks: number; p_weight?: boolean; p_waist?: boolean; p_lift_exercise_id?: string }
        Returns: Json
      }
      /* Thử thách (#9): tổng quan đếm người tham gia thật và tính tiến độ ở
         server; nhận thưởng xác minh hoàn thành rồi mới ghi sổ xu. */
      community_challenges_overview: {
        Args: { p_offset_min?: number }
        Returns: {
          id: string
          title: string
          title_en: string | null
          description: string
          description_en: string | null
          target: number
          starts_on: string
          ends_on: string
          reward_coins: number
          participants: number
          joined: boolean
          progress: number
          claimed: boolean
        }[]
      }
      community_challenge_history: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          title: string
          title_en: string | null
          description: string
          description_en: string | null
          target: number
          starts_on: string
          ends_on: string
          coins: number
          claimed_at: string
        }[]
      }
      /* Tìm công thức theo tên món (#43): CHỈ trả ID — app đọc bài qua RLS. */
      community_find_recipes: {
        Args: { p_q: string }
        Returns: {
          post_id: string
        }[]
      }
      /* Tìm bài viết theo chú thích + tên (C): CHỈ trả ID — app đọc bài qua
         RLS. Xem `20260930220000_community_find_posts.sql`. */
      community_find_posts: {
        Args: { p_q: string }
        Returns: {
          post_id: string
        }[]
      }
      community_search_profiles: {
        Args: { p_q: string }
        Returns: {
          user_id: string
          handle: string
          display_name: string
          mascot_id: string | null
          is_official: boolean
          bio: string
          i_follow: boolean
        }[]
      }
      /* Huy hiệu thử thách của một người (#42): chỉ khi người ấy đã bật
         `show_badges` và hai người không chặn nhau; chỉ thử thách đã NHẬN
         THƯỞNG. Không trả ngày nhận (#88). Xem
         `20261001140000_community_badges_no_date.sql`. */
      community_user_badges: {
        Args: { p_user: string }
        Returns: {
          challenge_id: string
          title: string
        }[]
      }
      community_follow_suggestions: {
        Args: Record<PropertyKey, never>
        Returns: {
          user_id: string
          handle: string
          display_name: string
          mascot_id: string | null
          is_official: boolean
          bio: string
          recent_posts: number
        }[]
      }
      community_my_hidden_reasons: {
        Args: Record<PropertyKey, never>
        Returns: {
          post_id: string | null
          comment_id: string | null
          reporters: number
          top_reason: string | null
          review_requested: boolean
          removed: boolean
          review_upheld: boolean
        }[]
      }
      community_set_comments_off: {
        Args: { p_post_id: string; p_off: boolean }
        Returns: undefined
      }
      community_user_stats: {
        Args: { p_user: string }
        Returns: {
          posts: number
          likes: number
          tries: number
        }[]
      }
      community_appeal: {
        Args: { p_post_id: string | null; p_comment_id: string | null; p_message: string }
        Returns: undefined
      }
      my_app_role: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      mod_hide: {
        Args: { p_type: string; p_id: string; p_reason: string }
        Returns: undefined
      }
      mod_restore: {
        Args: { p_type: string; p_id: string; p_reason: string }
        Returns: undefined
      }
      mod_remove: {
        Args: { p_type: string; p_id: string; p_reason: string }
        Returns: undefined
      }
      mod_dismiss: {
        Args: { p_type: string; p_id: string; p_reason: string }
        Returns: number
      }
      mod_decide_appeal: {
        Args: { p_appeal: string; p_approve: boolean; p_reason: string }
        Returns: undefined
      }
      mod_dashboard: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      mod_reports: {
        Args: { p_status?: string; p_limit?: number }
        Returns: Json
      }
      mod_target: {
        Args: { p_type: string; p_id: string }
        Returns: Json
      }
      mod_appeals: {
        Args: { p_status?: string; p_limit?: number }
        Returns: Json
      }
      admin_audit: {
        Args: { p_limit?: number; p_before?: number; p_action?: string }
        Returns: Json
      }
      admin_users: {
        Args: { p_query?: string; p_limit?: number }
        Returns: Json
      }
      admin_user: {
        Args: { p_user: string }
        Returns: Json
      }
      admin_set_role: {
        Args: { p_user: string; p_role: string; p_reason: string }
        Returns: undefined
      }
      admin_art: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_add_art: {
        Args: {
          p_kind: string
          p_style: string
          p_tags: string[]
          p_path: string
          p_alt_en: string
          p_alt_vi: string
          p_sort?: number
        }
        Returns: string
      }
      admin_set_art_active: {
        Args: { p_art: string; p_active: boolean; p_reason: string }
        Returns: undefined
      }
      community_request_review: {
        Args: { p_post_id?: string; p_comment_id?: string }
        Returns: undefined
      }
      community_mark_notifications_read: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      claim_community_challenge: {
        Args: { p_challenge: string; p_offset_min?: number }
        Returns: number
      }
      share_progress: {
        Args: {
          p_weeks: number
          p_weight?: boolean
          p_waist?: boolean
          p_lift_exercise_id?: string
          p_caption?: string
          p_visibility?: string
        }
        Returns: string
      }
      /* Bài Recipe (#7): cũng là lối duy nhất sinh ra một bài loại ấy. Chỉ ID của
         bữa và phần CHỮ đi lên; mọi con số dinh dưỡng do server đọc lại từ
         `meal_entries` + `meal_entry_items` của chính người gọi. */
      share_recipe: {
        Args: { p_entry_id: string; p_title: string; p_caption?: string; p_visibility?: string }
        Returns: string
      }
      /* #163: ba đường chia sẻ nhận ảnh của thư viện. Tên riêng, không quá tải
         `share_*`: server kiểm ảnh đúng loại và còn dùng trước khi tạo bài. */
      share_workout_with_art: {
        Args: { p_session_id: string; p_caption: string; p_visibility: string; p_minutes: number | null; p_art_id: string }
        Returns: string
      }
      share_recipe_with_art: {
        Args: { p_entry_id: string; p_title: string; p_caption: string; p_visibility: string; p_art_id: string }
        Returns: string
      }
      share_progress_with_art: {
        Args: {
          p_weeks: number
          p_weight: boolean
          p_waist: boolean
          p_lift_exercise_id: string | null
          p_caption: string
          p_visibility: string
          p_art_id: string
        }
        Returns: string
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

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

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
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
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
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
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
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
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
    : never = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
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
    : never = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
