// Skill catalog (shared between profiles and jobs). Matching uses these exact names.
// Free-typed skills still work on profiles, but only catalog names match jobs automatically.
export const SKILL_GROUPS = {
  Electrical: ['Electrical Power', 'Control Systems', 'PLC', 'BMS', 'Automation', 'Substations', 'Power Quality', 'SCADA', 'Lighting Design', 'AutoCAD Electrical'],
  Mechanical: ['HVAC', 'Piping', 'Pumps', 'Thermal Design', 'Plumbing', 'Fire Protection', 'SolidWorks', 'Refrigeration', 'Maintenance', 'AutoCAD'],
  Civil: ['Structural Design', 'Reinforced Concrete', 'Steel Structures', 'Geotechnical', 'Surveying', 'Road Design', 'Quantity Surveying', 'Site Supervision', 'Revit', 'Primavera'],
  Communications: ['Telecom Networks', 'Fiber Optics', 'RF Engineering', 'Wireless', 'VoIP', 'Network Security', 'CCTV Systems', 'IP Networks'],
  Architecture: ['Architectural Design', 'Interior Design', '3D Rendering', 'Urban Planning', 'Revit', 'AutoCAD', 'SketchUp'],
};
export const COMMON_SKILLS = ['AutoCAD', 'Revit', 'BMS', 'HVAC', 'Project Management', 'Safety (HSE)', 'Excel', 'Primavera'];
export const suggestionsFor = (dept) => [...new Set([...(SKILL_GROUPS[dept] || []), ...COMMON_SKILLS])];
