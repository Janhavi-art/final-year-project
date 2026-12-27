import { getSupabaseClient } from '../lib/supabase';
import type { DepartmentDashboardRecord } from '../types/database';

export async function getDepartmentFacultyDashboard(
  departmentId: string,
  cycleId: string
): Promise<DepartmentDashboardRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('department_faculty_dashboard')
    .select('*')
    .eq('department_id', departmentId)
    .eq('cycle_id', cycleId)
    .order('faculty_name');

  if (error) throw error;
  return (data ?? []) as DepartmentDashboardRecord[];
}

export interface DepartmentKpiPerformanceRecord {
  department_id: string;
  department_name: string;
  cycle_id: string;
  academic_year: string;
  category_number: number;
  category_name: string;
  defined_kpi_items: number;
  planned_kpi_items: number;
  faculty_with_items: number;
}

export async function getDepartmentKpiPerformance(
  departmentId: string,
  cycleId: string
): Promise<DepartmentKpiPerformanceRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('department_kpi_performance')
    .select('*')
    .eq('department_id', departmentId)
    .eq('cycle_id', cycleId)
    .order('category_number');

  if (error) throw error;
  return (data ?? []) as DepartmentKpiPerformanceRecord[];
}
