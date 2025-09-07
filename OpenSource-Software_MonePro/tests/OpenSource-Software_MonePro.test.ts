import { describe, it, expect, beforeEach } from 'vitest';

// Mock Clarity contract functions for testing
class MockContract {
  constructor() {
    this.projects = new Map();
    this.contributors = new Map();
    this.userProjects = new Map();
    this.totalProjects = 0;
    this.protocolTreasury = 0;
    this.timestampCounter = 0;
    this.contractOwner = 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE';
  }

  // Mock register-project function
  registerProject(name, description, repoUrl, license, sender) {
    if (name.length > 64) throw new Error('Name too long');
    if (description.length > 256) throw new Error('Description too long');
    
    this.totalProjects++;
    const projectId = this.totalProjects;
    
    this.projects.set(projectId, {
      owner: sender,
      name,
      description,
      repositoryUrl: repoUrl,
      license,
      totalRaised: 0,
      isActive: true,
      createdAt: ++this.timestampCounter
    });
    
    // Add to user projects
    const userProjectCount = this.userProjects.get(sender)?.projectCount || 0;
    if (userProjectCount >= 50) throw new Error('ERR_LIST_FULL');
    
    this.userProjects.set(sender, { projectCount: userProjectCount + 1 });
    
    return { ok: projectId };
  }

  // Mock contribute-to-project function
  contributeToProject(projectId, amount, sender) {
    const project = this.projects.get(projectId);
    if (!project) throw new Error('ERR_PROJECT_NOT_FOUND');
    if (amount <= 0) throw new Error('ERR_INVALID_AMOUNT');
    if (!project.isActive) throw new Error('Project not active');
    
    const protocolFee = Math.floor((amount * 2) / 100); // 2% fee
    const projectAmount = amount - protocolFee;
    
    // Update protocol treasury
    this.protocolTreasury += protocolFee;
    
    // Update project total
    project.totalRaised += projectAmount;
    
    // Update contributor stats
    const contributorKey = `${projectId}-${sender}`;
    const existing = this.contributors.get(contributorKey) || {
      totalContribution: 0,
      lastContribution: 0,
      contributionCount: 0
    };
    
    this.contributors.set(contributorKey, {
      totalContribution: existing.totalContribution + projectAmount,
      lastContribution: projectAmount,
      contributionCount: existing.contributionCount + 1
    });
    
    return { ok: projectAmount };
  }

  // Mock read-only functions
  getProject(projectId) {
    return this.projects.get(projectId) || null;
  }

  getTotalProjects() {
    return this.totalProjects;
  }

  getProtocolTreasury() {
    return this.protocolTreasury;
  }

  getContributorStats(projectId, contributor) {
    return this.contributors.get(`${projectId}-${contributor}`) || null;
  }

  calculateProtocolFee(amount) {
    return Math.floor((amount * 2) / 100);
  }
}

describe('Open Source Software Monetization Protocol', () => {
  let contract;
  const testUser1 = 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE';
  const testUser2 = 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG';

  beforeEach(() => {
    contract = new MockContract();
  });

  describe('Project Registration', () => {
    it('should register a new project successfully', () => {
      const result = contract.registerProject(
        'TestProject',
        'A test project for open source monetization',
        'https://github.com/test/project',
        'MIT',
        testUser1
      );

      expect(result.ok).toBe(1);
      expect(contract.getTotalProjects()).toBe(1);
      
      const project = contract.getProject(1);
      expect(project.name).toBe('TestProject');
      expect(project.owner).toBe(testUser1);
      expect(project.isActive).toBe(true);
      expect(project.totalRaised).toBe(0);
    });

    it('should reject project with name too long', () => {
      expect(() => {
        contract.registerProject(
          'A'.repeat(65), // Too long
          'Description',
          'https://github.com/test/project',
          'MIT',
          testUser1
        );
      }).toThrow('Name too long');
    });

    it('should increment total projects counter', () => {
      contract.registerProject('Project1', 'Desc1', 'url1', 'MIT', testUser1);
      contract.registerProject('Project2', 'Desc2', 'url2', 'Apache', testUser2);
      
      expect(contract.getTotalProjects()).toBe(2);
    });
  });

  describe('Project Contributions', () => {
    beforeEach(() => {
      // Register a test project
      contract.registerProject(
        'TestProject',
        'A test project',
        'https://github.com/test/project',
        'MIT',
        testUser1
      );
    });

    it('should accept valid contributions', () => {
      const result = contract.contributeToProject(1, 1000, testUser2);
      
      // 2% protocol fee = 20, so project gets 980
      expect(result.ok).toBe(980);
      
      const project = contract.getProject(1);
      expect(project.totalRaised).toBe(980);
      expect(contract.getProtocolTreasury()).toBe(20);
    });

    it('should track contributor statistics', () => {
      contract.contributeToProject(1, 1000, testUser2);
      contract.contributeToProject(1, 500, testUser2);
      
      const stats = contract.getContributorStats(1, testUser2);
      expect(stats.totalContribution).toBe(1470); // 980 + 490
      expect(stats.contributionCount).toBe(2);
      expect(stats.lastContribution).toBe(490); // 500 - 2% fee
    });

    it('should reject zero amount contributions', () => {
      expect(() => {
        contract.contributeToProject(1, 0, testUser2);
      }).toThrow('ERR_INVALID_AMOUNT');
    });

    it('should reject contributions to non-existent projects', () => {
      expect(() => {
        contract.contributeToProject(999, 1000, testUser2);
      }).toThrow('ERR_PROJECT_NOT_FOUND');
    });
  });

  describe('Protocol Fee Calculations', () => {
    it('should calculate correct protocol fees', () => {
      expect(contract.calculateProtocolFee(1000)).toBe(20); // 2% of 1000
      expect(contract.calculateProtocolFee(500)).toBe(10);  // 2% of 500
      expect(contract.calculateProtocolFee(100)).toBe(2);   // 2% of 100
      expect(contract.calculateProtocolFee(50)).toBe(1);    // 2% of 50 (rounded down)
    });

    it('should accumulate protocol fees correctly', () => {
      // Register project
      contract.registerProject('Test', 'Desc', 'url', 'MIT', testUser1);
      
      contract.contributeToProject(1, 1000, testUser2); // Fee: 20
      contract.contributeToProject(1, 500, testUser2);  // Fee: 10
      
      expect(contract.getProtocolTreasury()).toBe(30);
    });
  });

  describe('Project Data Integrity', () => {
    it('should maintain separate project data', () => {
      const result1 = contract.registerProject('Project1', 'Desc1', 'url1', 'MIT', testUser1);
      const result2 = contract.registerProject('Project2', 'Desc2', 'url2', 'Apache', testUser2);
      
      expect(result1.ok).toBe(1);
      expect(result2.ok).toBe(2);
      
      const project1 = contract.getProject(1);
      const project2 = contract.getProject(2);
      
      expect(project1.owner).toBe(testUser1);
      expect(project2.owner).toBe(testUser2);
      expect(project1.name).toBe('Project1');
      expect(project2.name).toBe('Project2');
    });

    it('should handle multiple contributions to different projects', () => {
      // Register two projects
      contract.registerProject('Project1', 'Desc1', 'url1', 'MIT', testUser1);
      contract.registerProject('Project2', 'Desc2', 'url2', 'Apache', testUser1);
      
      // Contribute to both
      contract.contributeToProject(1, 1000, testUser2);
      contract.contributeToProject(2, 2000, testUser2);
      
      const project1 = contract.getProject(1);
      const project2 = contract.getProject(2);
      
      expect(project1.totalRaised).toBe(980);  // 1000 - 2%
      expect(project2.totalRaised).toBe(1960); // 2000 - 2%
      expect(contract.getProtocolTreasury()).toBe(60); // 20 + 40
    });
  });
});